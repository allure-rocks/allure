# frozen_string_literal: true

require "rails_helper"

RSpec.describe PowerEfforts::Rebuild do
  let(:user) { create(:user) }

  def steady_points(seconds, watts, step: 1)
    (0..seconds).step(step).map do |second|
      { "t" => second, "d" => second * 5.0, "pw" => watts }
    end
  end

  def workout_with_track(sport, seconds: 400, watts: 200)
    workout = create(:workout, user:, sport:)
    create(:track_segment, workout:, distance: seconds * 5.0, geom: nil,
                           points: steady_points(seconds, watts))
    workout
  end

  it "persists the curve and stamps the generation marker" do
    sport = catalog_sport("cycling")
    workout = workout_with_track(sport)

    described_class.new(workout:).call

    expect(workout.power_efforts.order(:duration_seconds).pluck(:duration_key, :average_power))
      .to eq([ [ "s5", 200 ], [ "min1", 200 ], [ "min5", 200 ] ])
    expect(workout.reload.power_efforts_version).to eq(Allure::Power::Efforts::VERSION)
  end

  it "persists nothing for a sport that does not record power and clears stale rows" do
    running = catalog_sport("running")
    workout = workout_with_track(running)
    create(:power_effort, workout:, user:, sport: running)

    described_class.new(workout:).call

    expect(workout.power_efforts.reload).to be_empty
    expect(workout.reload.power_efforts_version).to eq(Allure::Power::Efforts::VERSION)
  end

  it "is idempotent" do
    workout = workout_with_track(catalog_sport("cycling"))

    described_class.new(workout:).call
    first = workout.power_efforts.order(:duration_key).pluck(:duration_key, :average_power)
    described_class.new(workout:).call

    expect(workout.power_efforts.order(:duration_key).pluck(:duration_key, :average_power)).to eq(first)
  end

  it "never rebuilds a credit row" do
    source = workout_with_track(catalog_sport("cycling"))
    credit = create(:workout, :credit, user:, sport: source.sport, credited_from: source)

    expect(described_class.new(workout: credit).call).to eq([])
    expect(credit.power_efforts.reload).to be_empty
  end

  it "never rebuilds a manual entry" do
    manual = create(:workout, :manual, user:, sport: catalog_sport("cycling"))

    expect(described_class.new(workout: manual).call).to eq([])
    expect(manual.power_efforts.reload).to be_empty
  end
end
