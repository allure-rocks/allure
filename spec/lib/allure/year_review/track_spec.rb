# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::YearReview::Track do
  def segment(coordinates)
    factory = RGeo::Geographic.spherical_factory(srid: 4326)
    geom = factory.line_string(coordinates.map { |longitude, latitude| factory.point(longitude, latitude) })
    instance_double(TrackSegment, positioned?: true, geom:)
  end

  def workout(segments, positioned: true)
    instance_double(Workout, positioned?: positioned, track_segments: segments)
  end

  it "projects each recording segment into its own bounded SVG path" do
    first = segment([ [ 6.0, 45.0 ], [ 6.001, 45.001 ], [ 6.002, 45.002 ] ])
    second = segment([ [ 6.01, 45.01 ], [ 6.011, 45.011 ] ])

    result = described_class.new(workout([ first, second ]), max_points: 20).call

    expect(result.paths.length).to eq(2)
    expect(result.points_count).to eq(5)
    expect(result.paths).to all(start_with("M "))
    expect(result.paths.join).not_to include("6.001", "45.001")
    expect(result).to be_frozen
    expect(result.paths).to be_frozen
  end

  it "simplifies a dense track to the point budget" do
    coordinates = Array.new(500) { |index| [ 6.0 + (index * 0.00001), 45.0 + (index.odd? ? 0.001 : -0.001) ] }

    result = described_class.new(workout([ segment(coordinates) ]), max_points: 40).call

    expect(result.points_count).to be_between(2, 40)
    expect(result.paths.length).to eq(1)
  end

  it "unwraps the antimeridian before projecting" do
    track = segment([ [ 179.999, 0.0 ], [ -179.999, 0.0 ], [ -179.998, 0.001 ] ])

    result = described_class.new(workout([ track ])).call

    numbers = result.paths.first.scan(/-?\d+(?:\.\d+)?/).map(&:to_f)
    expect(numbers).to all(be_finite)
  end

  it "draws nothing without geometry or when separate segments cannot fit the budget" do
    expect(described_class.new(workout([], positioned: false)).call).to be_nil

    segments = Array.new(11) { segment([ [ 6.0, 45.0 ], [ 6.001, 45.001 ] ]) }
    expect(described_class.new(workout(segments), max_points: 20).call).to be_nil
  end
end
