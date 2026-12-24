# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Gpx::ElevationOutliers do
  let(:started_at) { Time.zone.parse("2026-06-01 08:00:00 UTC") }

  def point(second, elevation, heart_rate: 120)
    Allure::Gpx::Point.new(
      time: started_at + second,
      latitude: 45.0,
      longitude: 6.0,
      elevation:,
      heart_rate:
    )
  end

  def steady_piece(first_second, elevation: 100.0)
    (0...31).map { |index| point(first_second + index, elevation) }
  end

  describe ".filter" do
    it "discards a stretch of wild readings between two steady pieces and changes nothing else" do
      before = steady_piece(0)
      wild = (31...36).map { |second| point(second, second.odd? ? 9_405.0 : 1_394.0, heart_rate: 140) }
      after = steady_piece(36, elevation: 100.0)
      points = before + wild + after

      filtered = described_class.filter(points)
      expected = points.each_with_index.map do |reading, index|
        index.between?(31, 35) ? reading.with(elevation: nil) : reading
      end

      expect(filtered.length).to eq(points.length)
      expect(filtered).to eq(expected)
      expect(filtered[31].time).to eq(points[31].time)
      expect(filtered[31].latitude).to eq(points[31].latitude)
      expect(filtered[31].heart_rate).to eq(140)
    end

    it "discards a lone reading after long gaps when it is 400 m from both reliable neighbours" do
      points = steady_piece(0) + [ point(91, 500.0) ] + steady_piece(152)

      filtered = described_class.filter(points)

      expect(filtered[31].elevation).to be_nil
      expect(filtered.each_with_index.reject { |_reading, index| index == 31 }.map(&:first))
        .to eq(points.each_with_index.reject { |_reading, index| index == 31 }.map(&:first))
    end

    it "keeps a lone reading after long gaps when it is closer than 400 m" do
      points = steady_piece(0) + [ point(91, 499.0) ] + steady_piece(152)

      expect(described_class.filter(points)).to eq(points)
    end

    it "uses the only reliable neighbour for a lone final reading after a long gap" do
      steady = steady_piece(0)
      far = steady + [ point(3 * 60 * 60, 500.0) ]
      closer = steady + [ point(3 * 60 * 60, 499.0) ]

      filtered = described_class.filter(far)

      expect(filtered.length).to eq(far.length)
      expect(filtered.first(steady.length)).to eq(steady)
      expect(filtered.last.elevation).to be_nil
      expect(described_class.filter(closer)).to eq(closer)
    end

    it "keeps a lasting 60 m step when both pieces are reliable" do
      points = steady_piece(0, elevation: 100.0) + steady_piece(31, elevation: 160.0)

      expect(described_class.filter(points)).to eq(points)
    end

    it "keeps a real 20 m/s descent" do
      points = (0...31).map { |second| point(second, 1_000.0 - (second * 20.0)) }

      expect(described_class.filter(points)).to eq(points)
    end

    it "keeps alternating zeros and real altitudes when discarding them would remove more than half" do
      reliable = steady_piece(0)
      alternating = (31...71).map { |second| point(second, second.odd? ? 0.0 : 100.0) }
      points = reliable + alternating

      # The 40 singleton pieces would be discarded, out of 71 valid readings.
      # The reliable prefix makes the one-half safeguard, not the absence of a
      # reliable piece, responsible for keeping the whole segment.
      expect(described_class.filter(points)).to eq(points)
    end

    it "keeps every reading when no piece is reliable" do
      points = (0...5).map { |second| point(second, second.even? ? 100.0 : 500.0) }

      expect(described_class.filter(points)).to eq(points)
    end

    it "returns points without altitudes unchanged" do
      points = (0...3).map { |second| point(second, nil) }

      expect(described_class.filter(points)).to eq(points)
    end
  end
end
