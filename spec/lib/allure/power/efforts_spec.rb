# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Power::Efforts do
  let(:started_at) { Time.utc(2026, 1, 1, 8, 0, 0) }
  let(:segment_class) { Data.define(:position, :started_at, :distance, :points) }

  # `rows` are `[seconds, watts]` pairs; a nil wattage writes no reading, the
  # way a device omits the field. Each point advances five metres per second
  # unless `distance:` is given.
  def segment(rows, position: 0, distance: :linear)
    points = rows.map do |seconds, watts|
      metres = distance == :linear ? seconds * 5.0 : distance
      { "t" => seconds, "d" => metres.to_f, "pw" => watts }.compact
    end
    segment_class.new(position:, started_at:, distance: points.last.fetch("d").to_f, points:)
  end

  # A dense 1 Hz stream holding `watts` for `seconds`.
  def steady(seconds, watts, from: 0)
    (from..(from + seconds)).map { |second| [ second, watts ] }
  end

  def find(segments, durations: described_class::DURATIONS)
    described_class.find(segments:, durations:, workout_started_at: started_at)
  end

  def effort(efforts, key)
    efforts.find { |candidate| candidate.duration_key == key }
  end

  describe "the duration table" do
    it "holds the five standard durations in order, each with its interval cap" do
      expect(described_class::DURATIONS.map(&:key)).to eq(%w[s5 min1 min5 min20 min60])
      expect(described_class::DURATIONS.map(&:seconds)).to eq([ 5, 60, 300, 1_200, 3_600 ])
      expect(described_class::DURATIONS.map(&:max_interval)).to eq([ 2, 10, 30, 30, 30 ])
      expect(described_class::VERSION).to eq(1)
    end
  end

  describe ".find" do
    it "returns the mean of a steady window for each covered duration" do
      efforts = find([ segment(steady(3_600, 200)) ], durations: described_class::DURATIONS)

      expect(efforts.map(&:duration_key)).to eq(%w[s5 min1 min5 min20 min60])
      expect(efforts.map(&:average_power)).to eq([ 200 ] * 5)
      expect(efforts.map(&:duration_seconds)).to eq([ 5, 60, 300, 1_200, 3_600 ])
    end

    it "weights a reading by the time it holds, not by its sample count" do
      # The §3.2 counterexample, on a duration wide enough to keep the 3 s
      # intervals: the optimum starts inside an interval.
      duration = described_class::Duration.new(key: "test", seconds: 5, max_interval: 30)
      efforts = find([ segment([ [ 0, 100 ], [ 3, 200 ], [ 6, 0 ], [ 20, 0 ] ]) ], durations: [ duration ])

      expect(efforts.one?).to be(true)
      expect(efforts.first.average_power).to eq(160)
      expect(efforts.first.started_at).to eq(started_at + 1)
    end

    it "counts coasting zeroes in the mean" do
      efforts = find([ segment(steady(10, 200) + steady(50, 0, from: 10)) ], durations: [ described_class::DURATIONS[1] ])

      expect(efforts.first.average_power).to eq(33)
    end

    it "holds a missing reading as 0 W" do
      rows = steady(60, 200).map { |seconds, watts| [ seconds, seconds == 30 ? nil : watts ] }
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[1] ])

      expect(efforts.first.average_power).to eq(197)
    end

    it "never bridges a break longer than 30 s" do
      rows = steady(10, 300) + steady(50, 100, from: 100)
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[1] ])

      expect(efforts).to be_empty
    end

    it "never bridges a recording segment boundary" do
      segments = [ segment(steady(10, 300), position: 0), segment(steady(50, 100, from: 10), position: 1) ]
      efforts = find(segments, durations: [ described_class::DURATIONS[1] ])

      expect(efforts).to be_empty
    end

    it "splits a run at the duration's own interval cap" do
      # One reading every five seconds: dense enough for a minute, too sparse
      # for five seconds.
      rows = (0..12).map { |index| [ index * 5, 250 ] }
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[0], described_class::DURATIONS[1] ])

      expect(effort(efforts, "s5")).to be_nil
      expect(effort(efforts, "min1").average_power).to eq(250)
    end

    it "rejects a reading at or above 2500 W" do
      rows = steady(120, 200).map { |seconds, watts| [ seconds, seconds == 60 ? 2_500 : watts ] }
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[1] ])

      expect(efforts.first.average_power).to eq(200)
    end

    it "rejects an isolated burst of at most two readings" do
      rows = steady(60, 100).map { |seconds, watts| [ seconds, (19..20).cover?(seconds) ? 1_200 : watts ] }
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[0] ])

      expect(efforts.first.average_power).to eq(100)
    end

    it "keeps a sustained effort the burst rule cannot mistake for a spike" do
      rows = steady(60, 100).map { |seconds, watts| [ seconds, (10..14).cover?(seconds) ? 1_200 : watts ] }

      expect(find([ segment(rows) ], durations: [ described_class::DURATIONS[0] ]).first.average_power).to eq(1_200)
    end

    it "rejects an isolated burst opening the workout" do
      # There is no reading before the first point: the last reading of the
      # workout must not stand in for that missing neighbour.
      rows = steady(60, 200)
      rows[0] = [ 0, 1_500 ]
      rows[-1] = [ 60, 1_500 ]
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[0] ])

      expect(efforts.first.average_power).to eq(200)
    end

    it "keeps the implausible readings of a later run at 0 W" do
      # The flagged indexes are those of the whole workout; slicing the points
      # into runs must not shift them onto another run's readings.
      rows = steady(60, 100) + steady(60, 100, from: 100).map do |seconds, watts|
        [ seconds, (119..120).cover?(seconds) ? 1_200 : watts ]
      end
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[0] ])

      expect(efforts.first.average_power).to eq(100)
    end

    it "stores no effort for an all-zero power stream" do
      expect(find([ segment(steady(120, 0)) ])).to be_empty
    end

    it "stores no effort when the workout is shorter than the duration" do
      expect(find([ segment(steady(30, 300)) ], durations: [ described_class::DURATIONS[3] ])).to be_empty
    end

    it "keeps the earlier window when two efforts tie" do
      rows = steady(60, 300) + steady(60, 300, from: 90)
      efforts = find([ segment(rows) ], durations: [ described_class::DURATIONS[1] ])

      expect(efforts.first.started_at).to eq(started_at)
    end

    it "keeps the offsets of a positioned window" do
      efforts = find([ segment(steady(60, 300)) ], durations: [ described_class::DURATIONS[1] ])

      expect(efforts.first.start_offset_meters).to eq(0.0)
      expect(efforts.first.end_offset_meters).to eq(300.0)
    end

    it "leaves the offsets empty when the workout records no distance" do
      efforts = find([ segment(steady(60, 300), distance: 0) ], durations: [ described_class::DURATIONS[1] ])

      expect(efforts.first.start_offset_meters).to be_nil
      expect(efforts.first.end_offset_meters).to be_nil
    end

    it "runs the curve on a long smart recording in linear time" do
      rows = Array.new(48_000) { |index| [ index + (index / 100.0), 200 + (index % 7) ] }
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      efforts = find([ segment(rows) ])

      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      expect(efforts.length).to eq(5)
      expect(elapsed).to be < 5.0
    end
  end
end
