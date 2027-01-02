# frozen_string_literal: true

require "rails_helper"

RSpec.describe Stats::YearFacts do
  let(:user) { create(:user, time_zone: "Europe/Paris") }
  let(:actor) { create(:actor, :local, user:) }
  let(:running) { catalog_sport("running") }

  def workout(started_at, owner: user, **attributes)
    create(:workout, user: owner, sport: running, started_at:, distance: 10_000, duration: 3_600, moving_time: 3_600,
                     pause_time: 0, **attributes)
  end

  def call(year: 2025) = described_class.new(user:, year:, today: Date.new(2026, 3, 1)).call

  def displays(result) = result.facts.map(&:display).join("\n").tr("\u00a0", " ")

  def friend(name)
    create(:actor, :local, user: create(:user, display_name: name))
  end

  it "reads the owner's year in their time zone, the past apart" do
    workout(Time.utc(2024, 12, 31, 23, 30)) # already 2025 in Paris
    workout(Time.utc(2024, 6, 1, 10))
    workout(Time.utc(2025, 12, 31, 23, 30)) # already 2026
    workout(Time.utc(2025, 6, 1, 10), owner: create(:user))

    result = call

    expect(result.input.activities.map(&:date)).to eq([ Date.new(2025, 1, 1) ])
    expect(result.input.history.map(&:date)).to eq([ Date.new(2024, 6, 1) ])
  end

  it "refuses a future year" do
    expect { call(year: 2027) }.to raise_error(ArgumentError, /future/)
  end

  it "leaves a game's own distance out unless the account counts it" do
    create(:workout, :game_distance, user:, started_at: Time.utc(2025, 5, 1))

    expect(call.input.activities.first).to have_attributes(distance: 0.0, ascent: 0.0)
    user.update!(count_game_distance: true)
    expect(call.input.activities.first.distance).to eq(250.0)
  end

  it "keeps a game-distance segment pass without its game time" do
    virtual = catalog_sport("cycling_virtual")
    marked = create(:workout, user:, sport: virtual, game_distance: true,
                              started_at: Time.utc(2025, 5, 1), distance: 10_000,
                              duration: 3_600, moving_time: 3_600, pause_time: 0)
    segment = create(:segment, user:, sport: virtual)
    create(:segment_effort, workout: marked, segment:, user:, sport: virtual, elapsed_time: 300)

    pass = call.input.segment_passes.sole

    expect(pass).to have_attributes(workout_id: marked.id, elapsed_time: nil)
  end

  it "keeps places by name and kind, and the owner's segment passes only" do
    mine = workout(Time.utc(2025, 5, 1, 8))
    create(:workout_place_name, workout: mine, name: "Le Signal", kind: "summit", position: 0)
    create(:segment_effort, workout: mine, sport: running)
    create(:segment_effort, workout: workout(Time.utc(2025, 5, 1), owner: create(:user)), sport: running)

    input = call.input

    expect(input.activities.first.places.map(&:to_h)).to eq([ { name: "Le Signal", kind: "summit" } ])
    expect(input.segment_passes.map(&:workout_id)).to eq([ mine.id ])
  end

  it "names a companion only from a mutual confirmation" do
    rows = Array.new(4) { workout(Time.utc(2025, 5, 1 + it, 8)) }
    confirmed, pending, declined, withdrawn = %w[Paul Pending Declined Withdrawn].map { friend(it) }
    rows.first(3).each { create(:workout_participation, workout: it, participant_actor: confirmed) }
    rows.each do |row|
      create(:workout_participation, :pending, workout: row, participant_actor: pending)
      create(:workout_participation, :declined, workout: row, participant_actor: declined)
      create(:workout_participation, :withdrawn, workout: row, participant_actor: withdrawn)
    end

    result = call

    expect(result.input.companions.map(&:name).uniq).to eq([ "Paul" ])
    expect(displays(result)).to include("3 activités partagées avec Paul cette année.")
    expect(displays(result)).not_to match(/Pending|Declined|Withdrawn/)
  end

  it "sees a companion from a linked recording and from a credit" do
    actor
    sophie = friend("Sophie")
    theirs = workout(Time.utc(2025, 5, 1, 8), owner: sophie.user)
    linked = workout(Time.utc(2025, 5, 1, 8))
    create(:workout_participation, kind: "link", workout: theirs, participant_actor: actor,
                                   participant_workout: linked)
    credited_source = workout(Time.utc(2025, 5, 2, 8), owner: sophie.user)
    create(:workout_participation, workout: credited_source, participant_actor: actor)
    credit = create(:workout, :credit, user:, sport: running, started_at: Time.utc(2025, 5, 2, 8),
                                       credited_from: credited_source, credited_by: sophie)

    expect(call.input.companions.map { [ it.workout_id, it.name ] })
      .to contain_exactly([ linked.id, "Sophie" ], [ credit.id, "Sophie" ])
  end

  it "costs the same number of queries for three workouts as for twelve" do
    paul = friend("Paul")
    add = lambda do |count, from|
      count.times do |i|
        row = workout(Time.utc(2025, from, 1 + i, 8))
        create(:workout_place_name, workout: row, position: 0)
        create(:segment_effort, workout: row, sport: running)
        create(:workout_participation, workout: row, participant_actor: paul)
      end
    end
    add.call(3, 2)
    baseline = count_queries { described_class.new(user: User.find(user.id), year: 2025, today: Date.new(2026, 1, 1)).call }
    add.call(9, 4)

    expect(count_queries { described_class.new(user: User.find(user.id), year: 2025, today: Date.new(2026, 1, 1)).call })
      .to eq(baseline)
    expect(baseline).to be <= 20
  end
end
