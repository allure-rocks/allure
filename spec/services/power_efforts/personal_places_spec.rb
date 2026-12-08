# frozen_string_literal: true

require "rails_helper"

RSpec.describe PowerEfforts::PersonalPlaces do
  let(:user) { create(:user) }
  let(:sport) { catalog_sport("cycling") }

  def effort(watts, started_at:, duration_key: "min5", owner: user, records_excluded: false)
    workout = create(:workout, user: owner, sport:, started_at:, records_excluded:)
    create(:power_effort, workout:, user: owner, sport:, duration_key:,
                          duration_seconds: 300, average_power: watts)
  end

  it "ranks the owner's own efforts by descending average power" do
    record = effort(300, started_at: 3.days.ago)
    second = effort(280, started_at: 2.days.ago)
    third = effort(260, started_at: 1.day.ago)
    fourth = effort(240, started_at: Time.current)

    places = described_class.new(user:, efforts: [ record, second, third, fourth ]).call

    expect(places).to eq(record.id => 1, second.id => 2, third.id => 3)
  end

  it "breaks a tie on the earlier start" do
    early = effort(300, started_at: 3.days.ago)
    late = effort(300, started_at: 2.days.ago)

    places = described_class.new(user:, efforts: [ late, early ]).call

    expect(places).to eq(early.id => 1, late.id => 2)
  end

  it "ignores a workout its owner excluded from records" do
    record = effort(300, started_at: 3.days.ago)
    excluded = effort(400, started_at: 2.days.ago, records_excluded: true)

    places = described_class.new(user:, efforts: [ record, excluded ]).call

    expect(places).to eq(record.id => 1)
  end

  it "never ranks another athlete's effort" do
    other = create(:user)
    mine = effort(300, started_at: 3.days.ago)
    theirs = effort(400, started_at: 2.days.ago, owner: other)

    expect(described_class.new(user:, efforts: [ mine, theirs ]).call).to eq(mine.id => 1)
  end
end
