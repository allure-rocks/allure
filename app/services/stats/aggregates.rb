# frozen_string_literal: true

module Stats
  # Workout aggregates bucketed in SQL. Buckets use the viewer's time zone
  # inside the group key (`AT TIME ZONE` + `date_trunc`); week keys are the
  # actual start-of-week date, Monday- or Sunday-anchored per
  # `users.week_start`. Results are sparse (periods without workouts are
  # absent, never zero-filled) and bounded to the most-recent workouts to cap
  # cost, unless the caller passes `limit: nil` for the unbounded all-time
  # window. No table; pure query. See docs/dev/WORKOUT.md.
  #
  # The period expression is built from Arel nodes (never string
  # interpolation), so even the dynamic time zone cannot become an injection
  # vector. Aggregate selections are static literals.
  class Aggregates
    RECENT_LIMIT = 2000
    GRANULARITIES = %w[day week month year].freeze

    def initialize(user:)
      @user = user
    end

    # `limit` caps the scan to the most recent workouts; nil scans the whole
    # history, which only the all-time window asks for. `range` is an inclusive
    # viewer-calendar Date range; its bounds are converted from the user's zone
    # to the naive UTC column. A bounded caller still passes `limit: nil` when
    # it must not lose rows to the recent-workout cap.
    def by_time(granularity:, sport_id: nil, limit: RECENT_LIMIT, range: nil, include_calorie_presence: false)
      raise ArgumentError, "unknown granularity: #{granularity.inspect}" unless GRANULARITIES.include?(granularity.to_s)

      period = period_node(granularity.to_s)
      scope = limit ? recent_workouts(limit) : @user.workouts
      scope = scope.where(sport_id:) if sport_id
      scope = scope.where(started_at: date_bounds(range)) if range
      rows = scope
        .group(period, :sport_id)
        .order(period, :sport_id)
        .select(
          period.as("period"),
          :sport_id,
          "COUNT(*) AS total_workouts",
          counted("SUM", :distance, "total_distance"),
          counted("AVG", :distance, "average_distance"),
          "COALESCE(SUM(moving_time), 0) AS total_duration",
          "AVG(moving_time) AS average_duration",
          counted("SUM", :ascent, "total_ascent"),
          counted("AVG", :ascent, "average_ascent"),
          counted("SUM", :descent, "total_descent"),
          counted("AVG", :descent, "average_descent"),
          "COALESCE(SUM(calories), 0) AS total_calories",
          counted("AVG", :average_speed, "average_speed"),
          counted("AVG", :average_pace, "average_pace"),
          "(ARRAY_AGG(uuid))[1] AS first_uuid"
        )
      rows = rows.select("COUNT(calories) AS calories_recorded") if include_calorie_presence
      rows.map { |row| serialize_row(row, include_period: true, include_calorie_presence:) }
    end

    def by_sport(sport_id: nil, include_calorie_presence: false)
      scope = recent_workouts
      scope = scope.where(sport_id:) if sport_id
      rows = scope
        .group(:sport_id)
        .order(:sport_id)
        .select(
          :sport_id,
          "COUNT(*) AS total_workouts",
          counted("SUM", :distance, "total_distance"),
          counted("AVG", :distance, "average_distance"),
          "COALESCE(SUM(moving_time), 0) AS total_duration",
          "AVG(moving_time) AS average_duration",
          counted("SUM", :ascent, "total_ascent"),
          counted("AVG", :ascent, "average_ascent"),
          counted("SUM", :descent, "total_descent"),
          counted("AVG", :descent, "average_descent"),
          "COALESCE(SUM(calories), 0) AS total_calories",
          counted("AVG", :average_speed, "average_speed"),
          counted("AVG", :average_pace, "average_pace")
        )
      rows = rows.select("COUNT(calories) AS calories_recorded") if include_calorie_presence
      rows.map { |row| serialize_row(row, include_period: false, include_calorie_presence:) }
    end

    private

    # One aggregate over a metric whose game-computed figures the account may
    # leave out of its totals (docs/dev/VIRTUAL-PLATFORMS.md §7.3): the
    # filtered expression replaces the bare column inside SUM or AVG. Sums keep
    # the zero the surfaces already read; averages stay nil when nothing is
    # countable.
    def counted(aggregate, metric, alias_name)
      inner = Arel::Nodes::NamedFunction.new(aggregate, [ Workout.counted_metric_node(metric, @user) ])
      total = aggregate == "SUM" ? Arel::Nodes::NamedFunction.new("COALESCE", [ inner, 0 ]) : inner
      Arel::Nodes::As.new(total, Arel.sql(alias_name))
    end

    def recent_workouts(limit = RECENT_LIMIT)
      recent = @user.workouts.order(started_at: :desc, id: :desc).limit(limit)
      Workout.from(recent, :workouts)
    end

    def date_bounds(range)
      zone = Time.find_zone!(@user.time_zone)
      first = range.begin
      following = range.end + 1
      first_bound = zone.local(first.year, first.month, first.day)
      following_bound = zone.local(following.year, following.month, following.day)
      first_bound...following_bound
    end

    # Viewer-timezoned bucket start as an Arel node. `started_at` is stored
    # as naive UTC wall-clock, so convert naive→UTC→zone (a single
    # `AT TIME ZONE` would misread it as zone-local). Sunday weeks shift by
    # a day around a Monday-anchored truncation.
    def period_node(granularity)
      started_at = Workout.arel_table[:started_at]
      as_utc = Arel::Nodes::InfixOperation.new("AT TIME ZONE", started_at, Arel::Nodes.build_quoted("UTC"))
      as_zone = Arel::Nodes::InfixOperation.new("AT TIME ZONE", as_utc, Arel::Nodes.build_quoted(@user.time_zone))
      trunc = ->(unit, expr) { Arel::Nodes::NamedFunction.new("date_trunc", [ Arel::Nodes.build_quoted(unit), expr ]) }

      case granularity
      when "day" then trunc.call("day", as_zone)
      when "week"
        if @user.week_start == "sunday"
          one_day = Arel.sql("'1 day'::interval")
          Arel::Nodes::InfixOperation.new("-",
            trunc.call("week", Arel::Nodes::InfixOperation.new("+", as_zone, one_day)),
            one_day)
        else
          trunc.call("week", as_zone)
        end
      when "month" then trunc.call("month", as_zone)
      when "year" then trunc.call("year", as_zone)
      end
    end

    def serialize_row(row, include_period:, include_calorie_presence: false)
      serialized = {
        sport_id: row.sport_id,
        total_workouts: row.total_workouts.to_i,
        total_distance: row.total_distance.to_f,
        average_distance: row.average_distance&.to_f,
        total_duration: row.total_duration.to_i,
        average_duration: row.average_duration&.to_f,
        total_ascent: row.total_ascent.to_f,
        average_ascent: row.average_ascent&.to_f,
        total_descent: row.total_descent.to_f,
        average_descent: row.average_descent&.to_f,
        total_calories: row.total_calories.to_i,
        average_speed: row.average_speed&.to_f,
        average_pace: row.average_pace&.to_f
      }
      serialized[:calories_recorded] = row.calories_recorded.to_i if include_calorie_presence
      return serialized unless include_period

      # A bucket holding one workout names it, so a period with a single
      # activity can open that activity rather than a one-row list.
      workout_id = Allure::ShortId.encode(row.first_uuid) if serialized[:total_workouts] == 1 && row.first_uuid
      serialized.merge(period: row.period.to_date, workout_id:)
    end
  end
end
