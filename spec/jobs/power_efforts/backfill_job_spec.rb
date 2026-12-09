# frozen_string_literal: true

require "rails_helper"

RSpec.describe PowerEfforts::BackfillJob do
  let(:sport) { catalog_sport("cycling") }

  def workout_with_track(version: 0, sport: self.sport)
    workout = create(:workout, sport:, power_efforts_version: version)
    create(:track_segment, workout:, distance: 400.0, geom: nil,
                           points: (0..400).map { |second| { "t" => second, "d" => second * 1.0, "pw" => 200 } })
    workout
  end

  it "rebuilds the pending recordings and recomputes their records" do
    workout = workout_with_track
    create(:power_record, user: workout.user, sport:, workout:, duration_key: "min5",
                          duration_seconds: 300, average_power: 250)

    described_class.perform_now

    expect(workout.power_efforts.count).to eq(3)
    expect(workout.reload.power_efforts_version).to eq(Allure::Power::Efforts::VERSION)
    expect(PowerRecord.find_by(user: workout.user, sport:, duration_key: "min5")).to be_present
  end

  it "skips a recording already at the current version" do
    workout = workout_with_track(version: Allure::Power::Efforts::VERSION)

    described_class.perform_now

    expect(workout.power_efforts.reload).to be_empty
  end

  it "skips a sport that does not record power" do
    running = catalog_sport("running")
    workout = workout_with_track(sport: running)

    described_class.perform_now

    expect(workout.power_efforts.reload).to be_empty
    expect(workout.reload.power_efforts_version).to eq(0)
  end

  it "announces no webhook" do
    workout_with_track

    expect(Webhooks::Events).not_to receive(:record_achieved)
    described_class.perform_now
  end
end
