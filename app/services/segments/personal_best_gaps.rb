# frozen_string_literal: true

module Segments
  # The time between each given segment effort and the athlete's personal best
  # on the same (segment, sport), in seconds: positive for a slower effort, and
  # for the record itself its margin over the second best time (zero or
  # negative). An effort alone on its (segment, sport) has no gap. Derived on
  # read with the order of `Segments::PersonalPlaces`, owner-only, never
  # published.
  #
  # A workout its owner excluded from records or marked as carrying the game's
  # own distance (`Workout.distance_records_eligible`, docs/dev/BEST-EFFORTS.md
  # §1.1, docs/dev/VIRTUAL-PLATFORMS.md §7.3) never holds the record and gets
  # no place, but its effort still reads a gap against the eligible record: the
  # owner compares the outing with what counts, without the outing ever
  # counting.
  class PersonalBestGaps
    def initialize(user:, efforts:)
      @user = user
      @efforts = Array(efforts)
    end

    # { segment_effort_id => seconds } for the efforts that have a reference.
    WINDOW = <<~SQL.squish
      PARTITION BY segment_id, sport_id ORDER BY elapsed_time ASC, started_at ASC, id ASC
      ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    SQL

    def call
      return {} if @user.nil? || @efforts.empty?

      rows = ranked_efforts
      gaps = rows.each_with_object({}) do |(id, elapsed, place, best, second), result|
        reference = place == 1 ? second : best
        result[id] = elapsed.to_i - reference.to_i unless reference.nil?
      end
      gaps.merge(excluded_gaps(rows.map(&:first)))
    end

    private

    # The eligible efforts of the given (segment, sport) pairs, ranked as
    # `PersonalPlaces` ranks them.
    def ranked_efforts
      ranked = @user.segment_efforts
        .where(segment_id: @efforts.map(&:segment_id).uniq, sport_id: @efforts.map(&:sport_id).uniq)
        .where(workout_id: Workout.distance_records_eligible.select(:id))
        .select(:id, :elapsed_time, Arel.sql(<<~SQL.squish))
          ROW_NUMBER() OVER (#{WINDOW}) AS place,
          FIRST_VALUE(elapsed_time) OVER (#{WINDOW}) AS best_time,
          NTH_VALUE(elapsed_time, 2) OVER (#{WINDOW}) AS second_time
        SQL

      SegmentEffort.from(ranked, :segment_efforts)
        .where(id: @efforts.map(&:id))
        .pluck(:id, :elapsed_time, :place, :best_time, :second_time)
    end

    # The efforts the ranking left out are the excluded ones: their reference is
    # the eligible record of their pair, which may belong to another workout.
    def excluded_gaps(ranked_ids)
      excluded = @efforts.reject { |effort| ranked_ids.include?(effort.id) }
      return {} if excluded.empty?

      best_times = @user.segment_efforts
        .where(segment_id: excluded.map(&:segment_id).uniq, sport_id: excluded.map(&:sport_id).uniq)
        .where(workout_id: Workout.distance_records_eligible.select(:id))
        .group(:segment_id, :sport_id)
        .minimum(:elapsed_time)

      excluded.each_with_object({}) do |effort, gaps|
        best = best_times[[ effort.segment_id, effort.sport_id ]]
        gaps[effort.id] = effort.elapsed_time.to_i - best.to_i unless best.nil?
      end
    end
  end
end
