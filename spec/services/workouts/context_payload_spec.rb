# frozen_string_literal: true

require "rails_helper"

RSpec.describe Workouts::ContextPayload do
  subject(:payload) { described_class.new(workout, user:).call(**options) }

  let(:options) { {} }
  let(:user) { create(:user) }
  let(:sport) { catalog_sport("cycling") }
  let(:workout) { create(:workout, user:, sport:) }

  def expect_no_game_figure_keys(value)
    hidden = Workout::GAME_DISTANCE_HIDDEN_METRIC_KEYS.map(&:to_s)
    case value
    when Hash
      value.each do |key, nested|
        expect(hidden).not_to include(key.to_s)
        expect_no_game_figure_keys(nested)
      end
    when Array
      value.each { |nested| expect_no_game_figure_keys(nested) }
    end
  end

  it "builds the owner-only sections in order" do
    expect(payload.keys).to eq(
      %i[account units workout equipment records_set laps splits best_efforts power_efforts segment_efforts training]
    )
    expect(payload[:account]).to eq(unit_system: "metric", time_zone: "Europe/Paris", week_start: "monday")
    expect(payload[:units]).to eq(described_class::UNITS)
    expect(payload[:workout]).to include(id: workout.to_param, sport_details: include(slug: "cycling"))
    expect(payload[:laps]).to include(:recorded, :detected, :truncated_sources)
    expect(payload[:splits]).to include(:distance, :rows, :truncated)
    expect(payload[:training]).to include(:window_days, :same_sport, :all_sports, :recent_same_sport)
    expect(payload[:training][:window_days]).to eq(28)
  end

  context "with power efforts and power records" do
    it "lists the curve with its personal place and the records the workout holds" do
      create(:power_effort, workout:, user:, sport:, duration_key: "min5", duration_seconds: 300, average_power: 320)
      create(:power_record, user:, sport:, workout:, duration_key: "min5", duration_seconds: 300, average_power: 320,
                            workout_started_at: workout.started_at)

      expect(payload[:power_efforts].sole).to include(duration_key: "min5", duration: 300, average_power: 320,
                                                      sport: "cycling", personal_place: 1)
      expect(payload[:records_set][:power_records].sole).to include(sport: "cycling", duration_key: "min5",
                                                                    duration: 300, average_power: 320)
    end
  end

  context "when the optional sections are switched off" do
    let(:options) do
      { include_laps: false, include_splits: false, include_efforts: false, include_training: false }
    end

    it "keeps only the always-present sections" do
      expect(payload.keys).to eq(%i[account units workout equipment records_set])
    end
  end

  context "with a game-distance workout" do
    let(:sport) { catalog_sport("rowing_virtual") }
    let(:options) { { include_training: false } }
    let(:workout) do
      create(:workout, user:, sport:, game_distance: true, distance: 62_400.0,
               average_speed: 4.0, average_pace: 250, average_power: 220, max_power: 300,
               ascent: 120.0, descent: 40.0, min_elevation: 100.0, max_elevation: 220.0)
    end

    before do
      create(:lap, workout:)
      create(:detected_lap, workout:)
      create(:detected_lap, :power_interval, workout:)
      create(:detected_lap, :speed_interval, workout:)
      create(:detected_lap, :climb, workout:)
      create(:detected_lap, :descent, workout:)
      create(:segment_effort, workout:)
      create(:track_segment, workout:)
    end

    it "leaves every game figure out of the context while keeping power" do
      workout.update_column(:data_anomalies, { "impact" => { "max_speed" => { "plausible" => 8.0 } } })

      expect(payload).not_to have_key(:splits)
      expect(payload[:laps][:detected].keys).to contain_exactly("pause", "power_interval")
      expect(payload[:workout]).to include(game_distance: true, average_power: 220)
      expect(payload[:workout][:plausible_values]).not_to have_key("max_speed")
      expect(payload[:laps][:recorded].sole).to include(average_power: 210)
      expect(payload[:laps][:detected]["power_interval"].sole).to include(average_power: 280)
      expect(payload[:segment_efforts].sole).to include(average_power: 200)

      expect_no_game_figure_keys(payload.except(:units))
    end

    it "keeps the compact row's keys and nulls only its game figures" do
      row = described_class.summary(workout, user)

      expect(row).to include(distance: 62_400, game_distance: true, ascent: nil,
                             average_speed: nil, average_pace: nil, average_power: 220)
      expect(row.keys.index(:game_distance)).to eq(row.keys.index(:distance) + 1)
    end
  end

  context "with the optional history section" do
    let(:options) { { include_history: true } }
    let(:workout) do
      create(:workout, user:, sport:, distance: 60_000.0,
                       started_at: Time.zone.parse("2026-11-17 09:00:00"))
    end

    it "adds one year of the same sport, without manual entries or later workouts" do
      create(:workout, user:, sport:, distance: 5_000.0,
                       started_at: Time.zone.parse("2026-10-01 09:00:00"))
      create(:workout, user:, sport:, distance: 7_000.0,
                       started_at: Time.zone.parse("2025-11-01 09:00:00"))
      create(:workout, user:, sport: catalog_sport("running"),
                       started_at: Time.zone.parse("2026-10-02 09:00:00"))
      create(:workout, :manual, user:, sport:, started_at: Time.zone.parse("2026-10-03 09:00:00"))
      create(:workout, user:, sport:, started_at: Time.zone.parse("2026-11-18 09:00:00"))

      history = payload[:history]

      expect(history[:window_days]).to eq(365)
      expect(history[:same_sport].map { it[:distance] }).to eq([ 5_000 ])
      expect(history[:older_same_sport]).to be(true)
      expect(history[:previous_workouts]).to eq(4)
      expect(history[:year_to_date][:workouts]).to eq(2)
      expect(history[:last_same_sport_at]).to eq("2026-10-03T09:00:00Z")
    end

    it "takes the gap from the latest workout of the sport, a typed session included" do
      create(:workout, user:, sport:, started_at: Time.zone.parse("2026-10-01 09:00:00"))
      create(:workout, :manual, user:, sport:, started_at: Time.zone.parse("2026-11-10 09:00:00"))
      create(:workout, user:, sport: catalog_sport("running"),
                       started_at: Time.zone.parse("2026-11-12 09:00:00"))

      expect(payload[:history][:last_same_sport_at]).to eq("2026-11-10T09:00:00Z")
    end

    it "counts this workout's places over the whole history and the year" do
      workout.update!(places: [ { "name" => "Chevreuse", "kind" => "start" } ])
      create(:workout, user:, sport:, started_at: Time.zone.parse("2026-10-01 09:00:00"),
                       places: [ { "name" => "Chevreuse", "kind" => "start" } ])
      create(:workout, user:, sport: catalog_sport("running"),
                       started_at: Time.zone.parse("2026-09-01 09:00:00"),
                       places: [ { "name" => "Chevreuse", "kind" => "start" } ])
      create(:workout, user:, sport:, started_at: Time.zone.parse("2025-01-01 09:00:00"),
                       places: [ { "name" => "Chevreuse", "kind" => "start" } ])

      expect(payload[:history][:places]).to eq("Chevreuse" => { seen_before: true, year_count: 2 })
    end

    it "writes no place history without a place" do
      expect(payload[:history][:places]).to eq({})
    end

    it "keeps the recorded route in order, with each place's nature" do
      workout.place_names.create!(user:, name: "Le Tour", kind: "hamlet", position: 0)
      workout.place_names.create!(user:, name: "Refuge Albert 1er", kind: "hut", position: 1)

      expect(payload[:history][:route_places]).to eq(
        [ { name: "Le Tour", kind: "hamlet" }, { name: "Refuge Albert 1er", kind: "hut" } ]
      )
    end

    it "counts the earlier outings of the sport, a typed session included" do
      create(:workout, user:, sport:, started_at: Time.zone.parse("2026-10-01 09:00:00"))
      create(:workout, :manual, user:, sport:, started_at: Time.zone.parse("2026-11-01 09:00:00"))
      create(:workout, user:, sport: catalog_sport("running"),
                       started_at: Time.zone.parse("2026-11-02 09:00:00"))

      expect(payload[:history][:sport_workouts]).to eq(2)
    end
  end

  context "with game-distance comparisons" do
    let(:sport) { catalog_sport("rowing_virtual") }
    let(:options) { { include_history: true } }
    let(:workout) do
      create(:workout, user:, sport:, started_at: Time.zone.parse("2026-11-17 09:00:00"), distance: 60_000.0)
    end

    it "leaves marked recordings out of same_sport while an unmarked one counts" do
      create(:workout, user:, sport:, game_distance: true, distance: 5_000.0,
                       started_at: Time.zone.parse("2026-10-01 09:00:00"))
      create(:workout, user:, sport:, distance: 7_000.0,
                       started_at: Time.zone.parse("2026-10-10 09:00:00"))

      expect(payload[:history][:same_sport].map { it[:distance] }).to eq([ 7_000 ])
    end

    it "leaves marked efforts out of own_history while an unmarked one counts" do
      segment = create(:segment, user:, sport:)
      marked = create(:workout, user:, sport:, game_distance: true,
                                started_at: Time.zone.parse("2026-10-01 09:00:00"))
      earlier = create(:workout, user:, sport:, started_at: Time.zone.parse("2026-10-10 09:00:00"))
      create(:segment_effort, workout: marked, segment:, user:, sport:, elapsed_time: 100,
                               started_at: marked.started_at)
      create(:segment_effort, workout: earlier, segment:, user:, sport:, elapsed_time: 300,
                               started_at: earlier.started_at)
      create(:segment_effort, workout:, segment:, user:, sport:, elapsed_time: 320, started_at: workout.started_at)

      history = payload[:segment_efforts].sole[:own_history]

      expect(history).to include(attempts: 2, best_time: 300)
      expect(history[:previous_attempt][:elapsed_time]).to eq(300)
    end
  end

  context "with game-distance totals" do
    let(:sport) { catalog_sport("rowing_virtual") }
    let(:workout) do
      create(:workout, user:, sport:, started_at: Time.zone.parse("2026-11-17 09:00:00"))
    end

    before do
      create(:workout, user:, sport:, game_distance: true, distance: 5_000.0,
                       started_at: Time.zone.parse("2026-10-25 09:00:00"))
      create(:workout, user:, sport:, distance: 7_000.0,
                       started_at: Time.zone.parse("2026-11-10 09:00:00"))
    end

    it "counts only the outings whose distance the total counts" do
      expect(payload[:training][:same_sport]).to include(workouts: 2, distance_workouts: 1, distance: 7_000)
      expect(payload[:training][:all_sports]).to include(workouts: 2, distance_workouts: 1, distance: 7_000)

      user.update!(count_game_distance: true)
      totals = described_class.new(workout, user:).call[:training]

      expect(totals[:same_sport]).to include(workouts: 2, distance_workouts: 2, distance: 12_000)
      expect(totals[:all_sports]).to include(workouts: 2, distance_workouts: 2, distance: 12_000)
    end
  end

  context "with the companions section" do
    let(:options) { { include_history: true, include_companions: true } }
    let(:workout) do
      create(:workout, user:, sport:, started_at: Time.zone.parse("2026-11-17 09:00:00"))
    end
    let!(:owner_actor) { create(:actor, :local, user:) }
    let(:sophie) { create(:user, display_name: "Sophie") }
    let(:sophie_actor) { create(:actor, :local, user: sophie) }

    it "names a confirmed participant and counts the outings already shared" do
      create(:workout_participation, workout:, participant_actor: sophie_actor)
      earlier = create(:workout, user:, sport:, started_at: Time.zone.parse("2026-11-07 09:00:00"))
      create(:workout_participation, workout: earlier, participant_actor: sophie_actor)

      people = payload[:companions][:people]

      expect(people.map { it[:name] }).to eq([ "Sophie" ])
      expect(people.first).to include(previous_together: 1, previous_this_year: 1)
    end

    it "counts an outing where the owner was the other account's participant" do
      create(:workout_participation, workout:, participant_actor: sophie_actor)
      theirs = create(:workout, user: sophie, sport:, started_at: Time.zone.parse("2026-11-07 09:00:00"))
      create(:workout_participation, workout: theirs, participant_actor: owner_actor)

      expect(payload[:companions][:people].first).to include(name: "Sophie", previous_together: 1)
    end

    it "names nobody pending, declined or withdrawn" do
      pending_account = create(:user, display_name: "Pending")
      declined_account = create(:user, display_name: "Declined")
      create(:workout_participation, :pending, workout:,
                                                  participant_actor: create(:actor, :local, user: pending_account))
      create(:workout_participation, :declined, workout:,
                                                   participant_actor: create(:actor, :local, user: declined_account))
      create(:workout_participation, :withdrawn, workout:, participant_actor: sophie_actor)

      expect(payload[:companions][:people]).to eq([])
    end

    it "keeps a remote name on one line, without a column break" do
      remote = create(:actor, display_name: "Sophie\n| Paul   #{'x' * 80}")
      create(:workout_participation, workout:, participant_actor: remote)

      name = payload[:companions][:people].first[:name]

      expect(name).to start_with("Sophie Paul ")
      expect(name).not_to include("\n", "|")
      expect(name.length).to be <= described_class::COMPANION_NAME_LIMIT
    end

    it "keeps the section out of the payload unless it is asked for" do
      expect(described_class.new(workout, user:).call.keys).not_to include(:companions)
      expect(described_class.new(workout, user:).call(include_history: true).keys).not_to include(:companions)
    end
  end

  it "serves the compact row of list_workouts to the same owner" do
    row = described_class.summary(workout, user)

    expect(row).to include(id: workout.to_param, sport: "cycling", origin: "import", game_distance: false)
    expect(row[:started_at]).to eq(workout.started_at.utc.iso8601)
    expect(row[:local_start]).to eq(workout.started_at.in_time_zone("Europe/Paris").iso8601)
    expect(row[:average_pace]).to be_a(Integer)
  end
end
