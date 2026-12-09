# frozen_string_literal: true

require "rails_helper"

RSpec.describe PowerEffort do
  it "is valid with the factory" do
    expect(build(:power_effort)).to be_valid
  end

  it "refuses a non-positive duration or power" do
    expect(build(:power_effort, duration_seconds: 0)).not_to be_valid
    expect(build(:power_effort, average_power: 0)).not_to be_valid
  end

  it "keeps one effort per workout and duration" do
    effort = create(:power_effort)
    duplicate = build(:power_effort, workout: effort.workout, user: effort.user, sport: effort.sport,
                                     duration_key: effort.duration_key)

    expect(duplicate).not_to be_valid
  end
end
