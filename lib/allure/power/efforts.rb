# frozen_string_literal: true

module Allure
  module Power
    # The power-duration curve of one workout (docs/dev/POWER.md): the highest
    # time-weighted mean power over each standard duration. Pure Ruby over
    # `Allure::Segments::PointStream`, so it runs on the analyzer's in-memory
    # segments at import and on the stored track at backfill, without ever
    # re-parsing the original file.
    #
    # Nothing is imputed: a workout with a partial power recording gets the
    # windows its readings cover and no others.
    module Efforts
      # A standard duration and the longest interval between two points a
      # window of that duration may hold (docs/dev/POWER.md §4): a smart
      # recording's single held reading must not become a 5 s record.
      Duration = Data.define(:key, :seconds, :max_interval)

      # Bumped only when the algorithm or the tables change; it stamps
      # `workouts.power_efforts_version`, whose backfill converges the rows.
      VERSION = 1

      DURATIONS = [
        Duration.new(key: "s5", seconds: 5, max_interval: 2),
        Duration.new(key: "min1", seconds: 60, max_interval: 10),
        Duration.new(key: "min5", seconds: 300, max_interval: 30),
        Duration.new(key: "min20", seconds: 1_200, max_interval: 30),
        Duration.new(key: "min60", seconds: 3_600, max_interval: 30)
      ].freeze

      # A reading at or above this is implausible (§3.1).
      IMPLAUSIBLE_CEILING_WATTS = 2_500
      # A maximal burst of at most IMPLAUSIBLE_BURST_READINGS readings, each at
      # least IMPLAUSIBLE_BURST_WATTS, is implausible when the readings around
      # it are at most IMPLAUSIBLE_BURST_RATIO of its smallest one.
      IMPLAUSIBLE_BURST_READINGS = 2
      IMPLAUSIBLE_BURST_WATTS = 1_000
      IMPLAUSIBLE_BURST_RATIO = 4
      # A run ends at an interval over this, and after this long without a
      # reading (§6.1).
      MAX_GAP_SECONDS = 30

      Effort = Data.define(
        :duration_key, :duration_seconds, :average_power, :started_at,
        :start_offset_meters, :end_offset_meters
      )

      module_function

      # One effort per covered duration, in the requested order. `durations`
      # defaults to the frozen table; a caller may narrow it, never extend it
      # past what the table records.
      def find(segments:, workout_started_at:, durations: DURATIONS)
        points = Allure::Segments::PointStream.new(segments:, workout_started_at:).call
        return [] if points.length < 2

        flagged = implausible_indexes(points)
        runs = build_runs(points)

        durations.filter_map do |duration|
          best = nil
          runs.each do |run|
            split_by_interval(run, duration.max_interval).each do |sub_run|
              best = better(best, best_window(sub_run, duration, flagged))
            end
          end
          best
        end
      end

      # One recording segment, split where the interval between two points
      # exceeds MAX_GAP_SECONDS and after MAX_GAP_SECONDS without a reading.
      def build_runs(points)
        runs = []
        current = []
        last_reading_at = nil

        points.each do |point|
          if current.any? && (point.segment_index != current.last.segment_index ||
                              point.time.to_f - current.last.time.to_f > MAX_GAP_SECONDS ||
                              (last_reading_at && point.time.to_f - last_reading_at > MAX_GAP_SECONDS))
            runs << current
            current = []
            last_reading_at = nil
          end
          current << point
          last_reading_at = point.time.to_f unless point.power.nil?
        end
        runs << current if current.any?
        runs
      end

      # A window never crosses an interval longer than the duration's own
      # maximum, so a sparse recording cannot hold a dense-looking record.
      def split_by_interval(points, max_interval)
        points.slice_when { |previous, current| current.time.to_f - previous.time.to_f > max_interval }.to_a
      end

      # Indexes of the points whose power reading holds 0 W: at or above the
      # ceiling, or held by an isolated implausible burst (§3.1). Computed from
      # the points, never from the stored anomaly findings, which are merged
      # and capped and would ignore a real sprint next to a spike. The key is
      # the point's own index in the whole workout, which survives the slicing
      # into runs and sub-runs.
      def implausible_indexes(points)
        flagged = {}
        points.each { |point| flagged[point.index] = true if point.power.to_i >= IMPLAUSIBLE_CEILING_WATTS }

        readings = points.each_index.select { |index| !points[index].power.nil? }
        position = 0
        while position < readings.length
          unless points[readings[position]].power.to_i >= IMPLAUSIBLE_BURST_WATTS
            position += 1
            next
          end

          first = position
          position += 1
          position += 1 while position < readings.length &&
                              points[readings[position]].power.to_i >= IMPLAUSIBLE_BURST_WATTS
          flag_burst(flagged, points, readings, first, position - 1)
        end

        flagged
      end

      # Flags the burst `readings[first..last]` when it is at most
      # IMPLAUSIBLE_BURST_READINGS long and every existing neighbouring reading
      # is at most IMPLAUSIBLE_BURST_RATIO smaller than its smallest one. A
      # burst opening the workout has no reading before it; `readings[-1]`
      # would name the last one, not a missing neighbour.
      def flag_burst(flagged, points, readings, first, last)
        return if last < first || last - first + 1 > IMPLAUSIBLE_BURST_READINGS

        burst = readings[first..last]
        smallest = burst.map { |index| points[index].power.to_i }.min
        before = first.zero? ? nil : readings[first - 1]
        neighbours = [ before, readings[last + 1] ].compact
        return unless neighbours.all? { |index| points[index].power.to_i <= smallest.to_f / IMPLAUSIBLE_BURST_RATIO }

        burst.each { |index| flagged[index] = true }
      end

      # The best window of one duration inside one run, checking both anchored
      # passes: a start on a recorded point with the end interpolated, and an
      # end on a recorded point with the start interpolated (§3.2). `flagged`
      # is keyed by the point's index in the whole workout, never by its
      # position in this run.
      def best_window(points, duration, flagged)
        return nil if points.length < 2

        times = points.map { |point| point.time.to_f }
        return nil if times.last - times.first < duration.seconds

        powers = points.map do |point|
          flagged[point.index] || point.power.nil? ? 0.0 : point.power.to_f
        end
        energy = cumulative_energy(times, powers)
        offsets = distance_offsets(points)

        best = start_anchored_window(points, times, powers, energy, offsets, duration)
        better(best, end_anchored_window(points, times, powers, energy, offsets, duration))
      end

      # `energy[i]` is the energy released before `times[i]`; the last point of
      # a run holds nothing (its reading never becomes energy).
      def cumulative_energy(times, powers)
        energy = Array.new(times.length, 0.0)
        (1...times.length).each do |index|
          energy[index] = energy[index - 1] + (powers[index - 1] * (times[index] - times[index - 1]))
        end
        energy
      end

      # The cumulative distance at each point, or nil when the workout records
      # no distance at all (a duration-only session).
      def distance_offsets(points)
        distances = points.map { |point| point.distance.to_f }
        return nil unless distances.last - distances.first > 0

        distances
      end

      def start_anchored_window(points, times, powers, energy, offsets, duration)
        best = nil
        last = times.length - 1
        cursor = 0

        (0...last).each do |start_index|
          start_time = times[start_index]
          target = start_time + duration.seconds
          break if target > times.last

          cursor = start_index + 1 if cursor < start_index + 1
          cursor += 1 while cursor < last && times[cursor + 1] <= target

          finish_energy = energy_at(times, powers, energy, cursor, target)
          best = better(best, candidate(
            points, times, offsets, duration, start_time, target,
            finish_energy - energy[start_index], start_index, cursor
          ))
        end
        best
      end

      def end_anchored_window(points, times, powers, energy, offsets, duration)
        best = nil
        cursor = 0

        (1...times.length).each do |end_index|
          target = times[end_index] - duration.seconds
          next if target < times.first

          cursor += 1 while cursor + 1 < end_index && times[cursor + 1] <= target

          start_energy = energy_at(times, powers, energy, cursor, target)
          best = better(best, candidate(
            points, times, offsets, duration, target, times[end_index],
            energy[end_index] - start_energy, cursor, end_index
          ))
        end
        best
      end

      # The energy released before an arbitrary time inside the run, linearly
      # interpolated in the interval that holds it.
      def energy_at(times, powers, energy, index, target)
        return energy[index] if index >= times.length - 1

        span = times[index + 1] - times[index]
        return energy[index] unless span.positive?

        energy[index] + (powers[index] * (target - times[index]))
      end

      def candidate(points, times, offsets, duration, start_time, end_time, window_energy, start_index, end_index)
        average_power = (window_energy / duration.seconds).round
        return nil unless average_power.positive?

        start_offset, end_offset = window_offsets(times, offsets, start_time, end_time, start_index, end_index)
        Effort.new(
          duration_key: duration.key,
          duration_seconds: duration.seconds,
          average_power:,
          started_at: time_at(points, times, start_time, start_index),
          start_offset_meters: start_offset,
          end_offset_meters: end_offset
        )
      end

      # Interpolates an arbitrary time back into the zone of the points.
      def time_at(points, times, target, index)
        return points[index].time if times[index] == target

        second = [ index + 1, points.length - 1 ].min
        span = times[second] - times[index]
        return points[index].time unless span.positive?

        points[index].time + ((target - times[index]) / span * (points[second].time - points[index].time))
      end

      def window_offsets(times, offsets, start_time, end_time, start_index, end_index)
        return [ nil, nil ] unless offsets

        [
          offset_at(times, offsets, start_time, start_index),
          offset_at(times, offsets, end_time, end_index)
        ]
      end

      def offset_at(times, offsets, target, index)
        second = [ index + 1, offsets.length - 1 ].min
        span = times[second] - times[index]
        return offsets[index] unless span.positive?

        offsets[index] + ((offsets[second] - offsets[index]) * ((target - times[index]) / span))
      end

      # Highest mean wins; ties break on the earlier start, then on the
      # earlier reading at that start.
      def better(current, candidate)
        return current unless candidate
        return candidate unless current
        return candidate if candidate.average_power > current.average_power
        return current if candidate.average_power < current.average_power
        return candidate if candidate.started_at < current.started_at

        current
      end
    end
  end
end
