# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::YearReview::Scenery do
  let(:controls) { [ [ 0, 400 ], [ 300, 150 ], [ 600, 380 ], [ 900, 250 ], [ 1200, 420 ] ] }
  let(:ridge) { described_class.ridge(controls, seed: 7) }

  it "draws the same organic ridge for the same seed and keeps the control points" do
    expect(ridge).to eq(described_class.ridge(controls, seed: 7))
    expect(ridge).not_to eq(described_class.ridge(controls, seed: 8))
    expect(ridge.length).to eq(65)
    expect(ridge).to include(*controls.map { |x, y| [ x.to_f, y.to_f ] })
    expect(ridge.map(&:first)).to eq(ridge.map(&:first).sort)
  end

  it "closes the ridge to the base line" do
    expect(described_class.area(ridge, 600)).to start_with("M 0.0 400.0 L ")
      .and end_with("L 1200.0 600.0 L 0.0 600.0 Z")
  end

  it "keeps a snow cap and a shaded face near their summit" do
    [ described_class.snow_cap(ridge, [ 300, 150 ], depth: 60, seed: 1),
      described_class.shade(ridge, [ 300, 150 ], depth: 90, seed: 1) ].each do |path|
      points = path.scan(/(-?[\d.]+) (-?[\d.]+)/).map { |x, y| [ x.to_f, y.to_f ] }

      expect(path).to start_with("M ").and end_with(" Z")
      expect(points.map(&:last).min).to be >= 120
      expect(points.map(&:last).max).to be <= 300
      expect(points.map(&:first).minmax).to satisfy { |min, max| min > 120 && max < 520 }
    end
  end

  it "narrows a ribbon from its start to its end" do
    centre = described_class.smooth([ [ 0, 600 ], [ 0, 100 ] ])
    points = described_class.ribbon(centre, from: 80, to: 4).scan(/(-?[\d.]+) (-?[\d.]+)/)
      .map { |x, _y| x.to_f }

    expect(points.first.abs).to eq(40.0)
    expect(points[centre.length - 1].abs).to eq(2.0)
  end

  it "interpolates the height under a point and clamps beyond the ends" do
    points = [ [ 0.0, 100.0 ], [ 10.0, 200.0 ] ]

    expect(described_class.height_at(points, 5)).to eq(150.0)
    expect(described_class.height_at(points, -5)).to eq(100.0)
    expect(described_class.height_at(points, 50)).to eq(200.0)
  end

  it "builds closed clouds, contour loops and pines" do
    expect(described_class.cloud(10, 100, 100)).to start_with("M 24.0 100.0 C ").and end_with(" Z")
    expect(described_class.contour(10, 10, 5, seed: 3)).to start_with("M ").and end_with(" Z")
    expect(described_class.pine(100, 200, 40)).to start_with("M 100.0 160.0").and end_with(" Z")
  end
end
