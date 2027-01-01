# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Stats::SuspiciousActivities do
  def activity(id:, slug: "running", virtual: false, recording: true, started_at: Time.utc(2026, 6, 1, 10),
               duration: 3_600, distance: 10_000.0, average_speed: 2.8, contested_metrics: [])
    described_class::Activity.new(
      id:, sport_slug: slug, virtual:, recording:, started_at:, duration:,
      distance:, average_speed:, contested_metrics:
    )
  end

  def reasons_for(activities, current_ids: activities.map(&:id))
    described_class.call(activities, current_ids:).to_h { |finding| [ finding.id, finding.reasons ] }
  end

  it "flags a non-empty contested_metrics" do
    expect(reasons_for([ activity(id: 1, contested_metrics: [ "distance" ]) ]))
      .to eq(1 => %i[contested_metrics])
  end

  it "flags both members of a probable duplicate, including a neighbour outside the requested ids" do
    first = activity(id: 1)
    second = activity(id: 2, slug: "trail", started_at: Time.utc(2026, 6, 1, 10, 10), distance: 10_100.0)

    expect(reasons_for([ first, second ], current_ids: [ 1 ])).to eq(1 => %i[probable_duplicate])
    expect(reasons_for([ first, second ])).to eq(
      1 => %i[probable_duplicate], 2 => %i[probable_duplicate]
    )
  end

  it "does not call overlapping recordings duplicates when their distances differ" do
    first = activity(id: 1)
    second = activity(id: 2, started_at: Time.utc(2026, 6, 1, 10, 10), distance: 10_500.0)

    expect(reasons_for([ first, second ])).to eq({})
  end

  it "requires both the absolute overlap and the share of the shorter recording" do
    short_overlap = activity(id: 2, started_at: Time.utc(2026, 6, 1, 10, 40))
    low_ratio = activity(id: 3, started_at: Time.utc(2026, 6, 1, 10, 20))

    expect(reasons_for([ activity(id: 1), short_overlap ])).to eq({})
    expect(reasons_for([ activity(id: 1), low_ratio ])).to eq({})
  end

  it "does not compare different sport families or non-recordings" do
    cycling = activity(id: 2, slug: "cycling")
    manual = activity(id: 3, recording: false)

    expect(reasons_for([ activity(id: 1), cycling, manual ])).to eq({})
  end

  it "flags an implausible distance independently of average speed" do
    expect(reasons_for([ activity(id: 1, distance: 2_000_001.0, average_speed: 5.0) ]))
      .to eq(1 => %i[implausible_distance])
  end

  it "flags an implausible average speed independently of distance" do
    expect(reasons_for([ activity(id: 1, average_speed: 20.0) ]))
      .to eq(1 => %i[implausible_average_speed])
  end

  it "leaves virtual and unlisted sports unchecked for implausible figures" do
    virtual = activity(id: 1, slug: "cycling_virtual", virtual: true, distance: 9_000_000.0, average_speed: 100.0)
    skiing = activity(id: 2, slug: "skiing_alpine", distance: 9_000_000.0, average_speed: 100.0)

    expect(reasons_for([ virtual, skiing ])).to eq({})
  end

  it "returns no finding for a healthy year and keeps reason order stable" do
    healthy = activity(id: 1)
    multiple = activity(id: 2, started_at: Time.utc(2026, 7, 1, 10), contested_metrics: [ "ascent" ], average_speed: 20.0)

    expect(reasons_for([ healthy ])).to eq({})
    expect(reasons_for([ multiple ])).to eq(2 => %i[contested_metrics implausible_average_speed])
  end
end
