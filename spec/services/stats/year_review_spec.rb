# frozen_string_literal: true

require "rails_helper"

RSpec.describe Stats::YearReview do
  let(:user) { create(:user, time_zone: "Europe/Paris", week_start: "monday") }
  let(:running) { catalog_sport("running") }
  let(:cycling) { catalog_sport("cycling") }

  def create_year_workout(user:, sport:, started_at:, distance: 1_000.0, moving_time: 600, ascent: 10.0, **attributes)
    defaults = {
      duration: moving_time + 60,
      pause_time: 60,
      average_speed: moving_time.positive? ? distance.to_f / moving_time : 0.0
    }
    create(:workout, user:, sport:, started_at:, distance:, moving_time:, ascent:, **defaults.merge(attributes))
  end

  def year_review(user:, year: 2026, today: Date.new(2027, 1, 15))
    described_class.new(user:, year:, today:).call
  end

  it "builds a complete year with zero-filled months and days, ranked sports and highlights" do
    january = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 15, 10), ascent: 100)
    february = create_year_workout(user:, sport: cycling, started_at: Time.utc(2026, 2, 1, 10),
      distance: 5_000, moving_time: 1_800, ascent: 50)
    december = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 12, 31, 10),
      distance: 2_000, moving_time: 900, ascent: 200)

    result = year_review(user:)

    expect(result).to have_attributes(year: 2026, in_progress: false, empty: false)
    expect(result.covered_range).to eq(Date.new(2026, 1, 1)..Date.new(2026, 12, 31))
    expect(result.totals).to have_attributes(workouts: 3, distance: 8_000.0, moving_time: 3_300, ascent: 350.0)
    expect(result.months.length).to eq(12)
    expect(result.months.map(&:workouts)).to eq([ 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 ])
    expect(result.busiest_month.month).to eq(2)
    expect(result.days.length).to eq(365)
    expect(result.active_day_count).to eq(3)
    expect(result.sports.map(&:sport)).to eq([ cycling, running ])
    expect(result.sports.first).to have_attributes(workouts: 1, distance: 5_000.0, moving_time: 1_800, ascent: 50.0)
    expect(result.sports.first.moving_time_share).to be_within(1e-12).of(1_800 / 3_300.0)
    expect(result.sports.second.moving_time_share).to be_within(1e-12).of(1_500 / 3_300.0)
    expect(result.highlights.longest_distance).to eq(february)
    expect(result.highlights.biggest_ascent).to eq(december)
    expect(result.highlights.longest_moving_time).to eq(february)
    expect(result.highlights.outing_of_the_year).to eq(february)
    expect(result.previous_year.totals.workouts).to eq(0)
    expect(result.previous_year.comparisons.distance).to have_attributes(previous: 0.0, percent: nil, direction: :none)
    expect(january).to be_persisted
  end

  it "compares a complete previous year but only the same elapsed period for a live year" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 6, 1, 10), distance: 1_200)
    create_year_workout(user:, sport: running, started_at: Time.utc(2025, 1, 1, 10), distance: 500)
    create_year_workout(user:, sport: running, started_at: Time.utc(2025, 12, 31, 10), distance: 5_000)

    complete = year_review(user:)
    live = year_review(user:, today: Date.new(2026, 6, 30))

    expect(complete.in_progress?).to be(false)
    expect(complete.previous_year.covered_range).to eq(Date.new(2025, 1, 1)..Date.new(2025, 12, 31))
    expect(complete.previous_year.totals.distance).to eq(5_500.0)
    expect(live.in_progress?).to be(true)
    expect(live.covered_range).to eq(Date.new(2026, 1, 1)..Date.new(2026, 6, 30))
    expect(live.previous_year.covered_range).to eq(Date.new(2025, 1, 1)..Date.new(2025, 6, 30))
    expect(live.previous_year.totals.distance).to eq(500.0)
    expect(live.previous_year.comparisons.distance).to have_attributes(current: 1_200.0, previous: 500.0, percent: 140.0, direction: :up)
    expect(live.days.length).to eq(365)
    expect(live.days.last).to have_attributes(date: Date.new(2026, 12, 31), workouts: 0, distance: 0.0)
  end

  it "assigns 31 December and 1 January by the owner's time zone, not naive UTC" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2025, 12, 31, 23, 30)) # 1 Jan in Paris
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 1, 0, 30))
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 12, 31, 22, 30)) # 31 Dec in Paris
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 12, 31, 23, 30)) # 1 Jan 2027 in Paris

    result = year_review(user:)

    expect(result.totals.workouts).to eq(3)
    expect(result.days.find { |day| day.date == Date.new(2026, 1, 1) }.workouts).to eq(2)
    expect(result.days.find { |day| day.date == Date.new(2026, 12, 31) }.workouts).to eq(1)
    expect(result.previous_year.totals.workouts).to eq(0)
  end

  it "returns an immutable empty value for a year without activities" do
    result = year_review(user:)

    expect(result).to be_frozen
    expect(result.empty?).to be(true)
    expect(result.totals).to be_frozen
    expect(result.totals).to have_attributes(workouts: 0, distance: 0.0, moving_time: 0, ascent: 0.0)
    expect(result.months.length).to eq(12)
    expect(result.months).to be_frozen
    expect(result.days.length).to eq(365)
    expect(result.days).to be_frozen
    expect(result.busiest_month).to be_nil
    expect(result.best_week).to be_nil
    expect(result.favourite_weekday).to be_nil
    expect(result.active_day_count).to eq(0)
    expect(result.longest_active_week_streak).to eq(0)
    expect(result.sports).to eq([])
    expect(result.highlights.longest_distance).to be_nil
    expect(result.highlights.biggest_ascent).to be_nil
    expect(result.highlights.longest_moving_time).to be_nil
    expect(result.highlights.outing_of_the_year).to be_nil
    expect(result.records.classic).to eq([])
    expect(result.records.efforts).to eq([])
    expect(result.records.power).to eq([])
    expect(result.most_used_equipment).to be_nil
    expect(result.places).to eq([])
    expect(result.suspicious_activities).to eq([])
  end

  def name_places(workout, *entries)
    entries.each_with_index do |(name, kind), position|
      workout.place_names.create!(user: workout.user, name:, kind: kind || "village", position:)
    end
  end

  it "ranks the places of the owner's covered year, by the owner's time zone" do
    first = create_year_workout(user:, sport: running, started_at: Time.utc(2025, 12, 31, 23, 30)) # 1 Jan in Paris
    second = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    outside = create_year_workout(user:, sport: running, started_at: Time.utc(2025, 12, 31, 22, 30))
    later = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 12, 31, 23, 30))
    other = create_year_workout(user: create(:user), sport: running, started_at: Time.utc(2026, 5, 1, 10))
    game = create_year_workout(user:, sport: catalog_sport("cycling_virtual"), started_at: Time.utc(2026, 6, 1, 10))
    name_places(first, [ "Vizille" ])
    name_places(second, [ "Vizille" ], [ "Col d’Ornon", "pass" ])
    name_places(outside, [ "Last year" ])
    name_places(later, [ "Next year" ])
    name_places(other, [ "Someone else’s" ], [ "Vizille" ])
    name_places(game, [ "Watopia", "virtual_venue" ])

    places = year_review(user:).places

    expect(places.map { [ it.name, it.workouts ] }).to eq([ [ "Col d’Ornon", 1 ], [ "Vizille", 2 ] ])
    expect(places.first).to be_a(described_class::Place).and have_attributes(weight: 1.0)
    expect(places.last.weight).to be_between(0, 1).exclusive
  end

  it "has no place when no workout of the year carries one" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))

    expect(year_review(user:).places).to eq([])
  end

  it "boosts only the places of the five longest and five highest outings" do
    ordinary = (1..6).map do |day|
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 3, day, 10),
        distance: 10_000 - day, ascent: 100 - day)
    end
    ordinary.each_with_index { |workout, index| name_places(workout, [ "Loop #{index + 1}" ]) }

    places = year_review(user:).places

    expect(places.map(&:name).last).to eq("Loop 6")
    expect(places.last.weight).to be < places.first.weight
  end

  it "seeds the comparisons with the account and the year" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10), distance: 1_000_000, ascent: 10_000)

    result = year_review(user:)
    seed = "#{user.id}:2026"

    expect(result.distance_comparison).to eq(Allure::Stats::ReferenceComparisons.distance(1_000_000, seed:))
    expect(result.elevation_comparison).to eq(Allure::Stats::ReferenceComparisons.elevation(10_000, seed:))
  end

  it "rejects a future year for the controller to answer 404" do
    expect { year_review(user:, year: 2027, today: Date.new(2026, 12, 31)) }
      .to raise_error(ArgumentError, "year is in the future")
  end

  it "handles a leap year and its 366-day grid" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2024, 2, 29, 12))

    result = year_review(user:, year: 2024, today: Date.new(2025, 1, 1))

    expect(result.days.length).to eq(366)
    expect(result.days.find { |day| day.date == Date.new(2024, 2, 29) }.workouts).to eq(1)
    expect(result.months[1].workouts).to eq(1)
  end

  it "leaves game distance and ascent out of totals and highlights unless the account counts them" do
    virtual = catalog_sport("cycling_virtual")
    ordinary = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 3, 1, 10), ascent: 100)
    game = create_year_workout(user:, sport: virtual, started_at: Time.utc(2026, 3, 2, 10),
      distance: 50_000, moving_time: 1_200, ascent: 5_000, game_distance: true)

    excluded = year_review(user:)

    expect(excluded.totals).to have_attributes(workouts: 2, distance: 1_000.0, moving_time: 1_800, ascent: 100.0)
    expect(excluded.highlights.longest_distance).to eq(ordinary)
    expect(excluded.highlights.biggest_ascent).to eq(ordinary)
    expect(excluded.sports.find { |row| row.sport == virtual }).to have_attributes(distance: 0.0, ascent: 0.0, moving_time: 1_200)

    user.update!(count_game_distance: true)
    counted = year_review(user:)

    expect(counted.totals).to have_attributes(distance: 51_000.0, ascent: 5_100.0)
    expect(counted.highlights.longest_distance).to eq(game)
    expect(counted.highlights.biggest_ascent).to eq(game)
  end

  it "prefers a positioned outing of the year without changing the longest-time highlight" do
    unpositioned = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 4, 1, 10),
      moving_time: 2_000, start_point: nil, bounds: nil, ascent: 0)
    positioned = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 4, 2, 10), moving_time: 1_000)

    result = year_review(user:)

    expect(result.highlights.longest_moving_time).to eq(unpositioned)
    expect(result.highlights.outing_of_the_year).to eq(positioned)
  end

  it "computes active days, consecutive weeks, best week and favourite weekday inside the year" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 1, 10), distance: 1_000)
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 5, 10), distance: 9_000)
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 6, 10), distance: 1_000)
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 12, 10), distance: 7_000)
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 13, 10), distance: 1_000)
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 19, 10), distance: 1_000)

    result = year_review(user:)

    expect(result.active_day_count).to eq(6)
    expect(result.longest_active_week_streak).to eq(4)
    expect(result.best_week).to have_attributes(
      start_date: Date.new(2026, 1, 5), end_date: Date.new(2026, 1, 11), workouts: 2, distance: 10_000.0
    )
    expect(result.favourite_weekday).to eq(1)
  end

  it "follows the account's Sunday week start" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 3, 10))
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 4, 10))

    expect(year_review(user:).longest_active_week_streak).to eq(1)

    user.update!(week_start: "sunday")
    expect(year_review(user:).longest_active_week_streak).to eq(2)
  end

  it "keeps only visible records still standing whose workout started in the covered year" do
    current = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    old = create_year_workout(user:, sport: running, started_at: Time.utc(2025, 5, 1, 10))
    other_user = create(:user)
    other = create_year_workout(user: other_user, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    Record.where(user_id: [ user.id, other_user.id ]).delete_all
    EffortRecord.where(user_id: [ user.id, other_user.id ]).delete_all
    PowerRecord.where(user_id: [ user.id, other_user.id ]).delete_all

    classic = Record.create!(user:, sport: running, record_type: "FD", value: current.distance,
      workout: current, workout_started_at: current.started_at)
    Record.create!(user:, sport: running, record_type: "AS", value: 2.0,
      workout: current, workout_started_at: current.started_at) # hidden for a pace sport
    Record.create!(user:, sport: running, record_type: "LD", value: old.moving_time,
      workout: old, workout_started_at: old.started_at)
    Record.create!(user: other_user, sport: running, record_type: "FD", value: other.distance,
      workout: other, workout_started_at: other.started_at)
    effort = create(:effort_record, user:, sport: running, workout: current, workout_started_at: current.started_at)
    create(:effort_record, user:, sport: running, workout: old, workout_started_at: old.started_at,
      distance_key: "km10", distance_meters: 10_000)
    create(:effort_record, user: other_user, sport: running, workout: other, workout_started_at: other.started_at)
    power = create(:power_record, user:, sport: running, workout: current, workout_started_at: current.started_at)
    create(:power_record, user:, sport: running, workout: old, workout_started_at: old.started_at,
      duration_key: "min10", duration_seconds: 600)
    create(:power_record, user: other_user, sport: running, workout: other, workout_started_at: other.started_at)

    records = year_review(user:).records

    expect(records.classic).to eq([ classic ])
    expect(records.efforts).to eq([ effort ])
    expect(records.power).to eq([ power ])
  end

  it "ranks the owner's equipment by counted distance and never reads another owner's gear" do
    first = create_year_workout(user:, sport: cycling, started_at: Time.utc(2026, 6, 1, 10), distance: 1_000)
    second = create_year_workout(user:, sport: cycling, started_at: Time.utc(2026, 6, 2, 10), distance: 5_000)
    bike = create(:equipment, user:)
    wheels = create(:equipment, user:)
    foreign = create(:equipment, user: create(:user))
    first.equipments << [ bike, wheels, foreign ]
    second.equipments << [ bike, foreign ]

    result = year_review(user:).most_used_equipment

    expect(result.equipment).to eq(bike)
    expect(result.workouts).to eq(2)
    expect(result.distance).to eq(6_000.0)
  end

  it "reports every suspicious reason and leaves a healthy activity unflagged" do
    contested = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 6, 1, 10), contested_metrics: [ "distance" ])
    first = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 6, 2, 10), distance: 10_000, moving_time: 3_600)
    second = create_year_workout(user:, sport: catalog_sport("trail"), started_at: Time.utc(2026, 6, 2, 10, 10),
      distance: 10_100, moving_time: 3_600)
    distance = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 6, 3, 10),
      distance: 2_000_001, average_speed: 5.0)
    speed = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 6, 4, 10), average_speed: 20.0)
    healthy = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 6, 5, 10))

    findings = year_review(user:).suspicious_activities.to_h { |row| [ row.workout, row.reasons ] }

    expect(findings).to eq(
      contested => %i[contested_metrics],
      first => %i[probable_duplicate],
      second => %i[probable_duplicate],
      distance => %i[implausible_distance],
      speed => %i[implausible_average_speed]
    )
    expect(findings).not_to have_key(healthy)
  end

  it "checks a duplicate across New Year but reports only the workout in the reviewed year" do
    previous = create_year_workout(user:, sport: running, started_at: Time.utc(2025, 12, 31, 22, 50),
      distance: 10_000, moving_time: 3_600) # 31 Dec 23:50 in Paris
    current = create_year_workout(user:, sport: running, started_at: Time.utc(2025, 12, 31, 23, 0),
      distance: 10_000, moving_time: 3_600) # 1 Jan 00:00 in Paris

    findings = year_review(user:).suspicious_activities

    expect(findings.map(&:workout)).to eq([ current ])
    expect(findings.first.reasons).to eq(%i[probable_duplicate])
    expect(findings.map(&:workout)).not_to include(previous)
  end

  it "returns no suspicious activity for a healthy year" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 7, 1, 10))
    create_year_workout(user:, sport: cycling, started_at: Time.utc(2026, 7, 2, 10))

    expect(year_review(user:).suspicious_activities).to eq([])
  end

  it "does not lose an older activity to the aggregates recent limit" do
    stub_const("Stats::Aggregates::RECENT_LIMIT", 1)
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 1, 10))
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 12, 1, 10))

    expect(year_review(user:).totals.workouts).to eq(2)
  end

  it "never leaks another user's workouts, highlights or data checks" do
    own = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 8, 1, 10), distance: 1_000)
    create_year_workout(user: create(:user), sport: running, started_at: Time.utc(2026, 8, 1, 10),
      distance: 90_000, contested_metrics: [ "distance" ])

    result = year_review(user:)

    expect(result.totals).to have_attributes(workouts: 1, distance: 1_000.0)
    expect(result.highlights.longest_distance).to eq(own)
    expect(result.suspicious_activities).to eq([])
  end
end
