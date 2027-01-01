# frozen_string_literal: true

module Stats
  # Owner-scoped, read-only figures for /me/year/:year. All persisted metrics
  # stay in SI units: metres and seconds. Dates and year boundaries use the
  # account's time zone; this object contains no formatting, translation or
  # HTML. See docs/dev/YEAR-REVIEW.md.
  class YearReview
    Comparison = Data.define(:current, :previous, :percent, :direction)
    Comparisons = Data.define(:workouts, :distance, :moving_time, :ascent)
    Totals = Data.define(:workouts, :distance, :moving_time, :ascent)
    PreviousYear = Data.define(:covered_range, :totals, :comparisons)
    Month = Data.define(:month, :workouts, :distance, :moving_time, :ascent)
    Day = Data.define(:date, :workouts, :distance, :moving_time, :ascent)
    Week = Data.define(:start_date, :end_date, :workouts, :distance, :moving_time, :ascent)
    SportTotal = Data.define(:sport, :workouts, :distance, :moving_time, :ascent, :moving_time_share)
    Highlights = Data.define(:longest_distance, :biggest_ascent, :longest_moving_time, :outing_of_the_year)
    Records = Data.define(:classic, :efforts, :power)
    EquipmentTotal = Data.define(:equipment, :workouts, :distance)
    SuspiciousActivity = Data.define(:workout, :reasons)
    Place = Allure::Stats::YearPlaces::Place

    Result = Data.define(
      :year, :in_progress, :covered_range, :empty,
      :totals, :previous_year,
      :months, :busiest_month,
      :days, :active_day_count, :longest_active_week_streak, :best_week, :favourite_weekday,
      :sports, :highlights, :records, :most_used_equipment, :places,
      :distance_comparison, :elevation_comparison, :suspicious_activities
    ) do
      def in_progress? = in_progress
      def empty? = empty

      # The screens the story has for this year, in order: one without data is
      # skipped (docs/dev/YEAR-REVIEW.md §2).
      def screens
        [
          ("opening" if totals.workouts.positive?),
          ("distance" if totals.distance.positive?),
          ("elevation" if totals.ascent.positive?),
          ("time" if totals.moving_time.positive? || active_day_count.positive?),
          ("sports" if sports.any? { |row| row.moving_time.positive? }),
          ("months" if busiest_month),
          ("outing" if highlights.outing_of_the_year),
          ("records" if records.to_h.values.any?(&:any?)),
          ("recap" if totals.workouts.positive?)
        ].compact
      end
    end

    WEEKDAY_ORDER = [ 1, 2, 3, 4, 5, 6, 0 ].freeze
    # Places of this many longest and this many highest outings are boosted.
    MEMORABLE_OUTINGS = 5
    TRENDS = Allure::Stats::Trends

    def initialize(user:, year:, today:)
      @user = user
      @year = Integer(year)
      @today = today.to_date
      @zone = Time.find_zone!(@user.time_zone)
      raise ArgumentError, "year is in the future" if @year > @today.year

      @covered_range = covered_range
      @previous_range = previous_range
    end

    def call
      series = TRENDS.new(aggregates.by_time(granularity: :day, limit: nil, range: @covered_range)).series(
        periods: Date.new(@year, 12, 31).yday,
        ending_on: Date.new(@year, 12, 31),
        granularity: :day
      )
      covered = TRENDS.between(series, @covered_range)
      totals = totals_from(TRENDS.totals(covered))
      workouts = workout_scope.to_a
      current = workouts.select { |workout| @covered_range.cover?(local_date(workout.started_at)) }
      weeks = build_weeks(covered)
      months = build_months(series)

      Result.new(
        year: @year,
        in_progress: in_progress?,
        covered_range: @covered_range.freeze,
        empty: totals.workouts.zero?,
        totals:,
        previous_year: build_previous_year(totals),
        months:,
        busiest_month: busiest_month(months),
        days: build_days(series),
        active_day_count: covered.count { |row| row[:workouts].positive? },
        longest_active_week_streak: longest_week_streak(weeks),
        best_week: weeks.select { |week| week.workouts.positive? }.max_by do |week|
          [ week.distance, week.moving_time, week.workouts ]
        end,
        favourite_weekday: favourite_weekday(covered),
        sports: build_sports(covered, current),
        highlights: build_highlights(current),
        records: build_records,
        most_used_equipment: build_most_used_equipment(current),
        places: build_places(current),
        distance_comparison: Allure::Stats::ReferenceComparisons.distance(totals.distance, seed: comparison_seed),
        elevation_comparison: Allure::Stats::ReferenceComparisons.elevation(totals.ascent, seed: comparison_seed),
        suspicious_activities: build_suspicious_activities(workouts, current)
      ).freeze
    end

    private

    def in_progress? = @year == @today.year

    def covered_range
      return Date.new(@year, 1, 1)..@today if in_progress?

      Date.new(@year, 1, 1)..Date.new(@year, 12, 31)
    end

    def previous_range
      return Allure::Stats::Periods.previous_range("year", today: @today) if in_progress?

      Date.new(@year - 1, 1, 1)..Date.new(@year - 1, 12, 31)
    end

    def aggregates = Stats::Aggregates.new(user: @user)

    # One account keeps its references from one reading of a year to the next.
    def comparison_seed = "#{@user.id}:#{@year}"

    def build_previous_year(current)
      previous = TRENDS.new(aggregates.by_time(granularity: :day, limit: nil, range: @previous_range)).series(
        periods: @previous_range.count,
        ending_on: @previous_range.end,
        granularity: :day
      )
      totals = totals_from(TRENDS.totals(previous))
      PreviousYear.new(
        covered_range: @previous_range.freeze,
        totals:,
        comparisons: Comparisons.new(
          workouts: compare(current.workouts, totals.workouts),
          distance: compare(current.distance, totals.distance),
          moving_time: compare(current.moving_time, totals.moving_time),
          ascent: compare(current.ascent, totals.ascent)
        ).freeze
      ).freeze
    end

    def compare(current, previous)
      values = TRENDS.compare(current:, previous:)
      Comparison.new(**values).freeze
    end

    def totals_from(values)
      Totals.new(
        workouts: values[:workouts].to_i,
        distance: values[:distance].to_f,
        moving_time: values[:duration].to_i,
        ascent: values[:ascent].to_f
      ).freeze
    end

    def build_days(series)
      series.map do |row|
        Day.new(
          date: row[:period], workouts: row[:workouts].to_i, distance: row[:distance].to_f,
          moving_time: row[:duration].to_i, ascent: row[:ascent].to_f
        ).freeze
      end.freeze
    end

    def build_months(series)
      series.group_by { |row| row[:period].month }.sort.map do |month, rows|
        values = TRENDS.totals(rows)
        Month.new(
          month:, workouts: values[:workouts].to_i, distance: values[:distance].to_f,
          moving_time: values[:duration].to_i, ascent: values[:ascent].to_f
        ).freeze
      end.freeze
    end

    def busiest_month(months)
      months.select { |month| month.workouts.positive? }.max_by do |month|
        [ month.workouts, month.moving_time, month.distance ]
      end
    end

    def build_weeks(covered)
      covered.group_by { |row| TRENDS.week_start_on_or_before(row[:period], @user.week_start) }.sort.map do |start, rows|
        values = TRENDS.totals(rows)
        Week.new(
          start_date: start, end_date: start + 6,
          workouts: values[:workouts].to_i, distance: values[:distance].to_f,
          moving_time: values[:duration].to_i, ascent: values[:ascent].to_f
        ).freeze
      end.freeze
    end

    def longest_week_streak(weeks)
      buckets = weeks.map { |week| { period: week.start_date, total_workouts: week.workouts } }
      TRENDS.new(buckets).streaks(week_start: @user.week_start, today: @covered_range.end)[:longest]
    end

    def favourite_weekday(covered)
      rows = covered.select { |row| row[:workouts].positive? }.group_by { |row| row[:period].wday }
      best = rows.map do |weekday, days|
        values = TRENDS.totals(days)
        [ weekday, values ]
      end.max_by do |weekday, values|
        [ values[:workouts], values[:duration], -WEEKDAY_ORDER.index(weekday) ]
      end
      best&.first
    end

    def build_sports(covered, current)
      totals = TRENDS.sport_totals(covered)
      sports = current.map(&:sport).index_by(&:id)
      moving_time = totals.values.sum { |values| values[:duration].to_i }
      totals.filter_map do |sport_id, values|
        sport = sports[sport_id]
        next unless sport

        SportTotal.new(
          sport:,
          workouts: values[:workouts].to_i,
          distance: values[:distance].to_f,
          moving_time: values[:duration].to_i,
          ascent: values[:ascent].to_f,
          moving_time_share: moving_time.positive? ? values[:duration].to_f / moving_time : 0.0
        ).freeze
      end.sort_by do |row|
        [ -row.moving_time, -row.distance, -row.workouts, row.sport.position, row.sport.id ]
      end.freeze
    end

    def build_highlights(current)
      longest_distance = current.select { |workout| workout.counted_distance.to_f.positive? }.max_by(&:counted_distance)
      biggest_ascent = current.select { |workout| workout.counted_ascent.to_f.positive? }.max_by(&:counted_ascent)
      longest_moving_time = current.select { |workout| workout.moving_time.positive? }.max_by(&:moving_time)
      positioned = current.select { |workout| workout.positioned? && workout.moving_time.positive? }
      outing = (positioned.any? ? positioned : current).select { |workout| workout.moving_time.positive? }.max_by(&:moving_time)
      Highlights.new(
        longest_distance:, biggest_ascent:, longest_moving_time:, outing_of_the_year: outing
      ).freeze
    end

    def build_records
      bounds = date_bounds(@covered_range)
      classic = @user.records.includes(:sport, :workout).where(workout_started_at: bounds)
        .order(workout_started_at: :desc, id: :desc).to_a
        .select { |record| ::Record.visible_type?(record.record_type, record.sport) }
      efforts = @user.effort_records.includes(:sport, :workout).where(workout_started_at: bounds)
        .order(workout_started_at: :desc, id: :desc).to_a
      power = @user.power_records.includes(:sport, :workout).where(workout_started_at: bounds)
        .order(workout_started_at: :desc, id: :desc).to_a
      Records.new(classic: classic.freeze, efforts: efforts.freeze, power: power.freeze).freeze
    end

    def build_most_used_equipment(current)
      totals = {}
      current.each do |workout|
        workout.equipments.each do |equipment|
          next unless equipment.user_id == @user.id

          row = totals[equipment.id] ||= { equipment:, workouts: 0, distance: 0.0 }
          row[:workouts] += 1
          row[:distance] += workout.counted_distance.to_f
        end
      end
      best = totals.values.max_by { |row| [ row[:distance], row[:workouts], -row[:equipment].id ] }
      return unless best

      EquipmentTotal.new(equipment: best[:equipment], workouts: best[:workouts], distance: best[:distance]).freeze
    end

    def build_places(current)
      rows = WorkoutPlaceName.where(user: @user, workout_id: current.map(&:id))
        .order(:workout_id, :position)
        .pluck(:workout_id, :name, :kind)
      Allure::Stats::YearPlaces.call(rows, memorable_ids: memorable_ids(current))
    end

    def memorable_ids(current)
      real = current.reject { |workout| workout.sport.virtual? }
      %i[counted_distance counted_ascent].flat_map do |metric|
        real.select { |workout| workout.public_send(metric).to_f.positive? }
          .sort_by { |workout| [ -workout.public_send(metric).to_f, workout.started_at, workout.id ] }
          .first(MEMORABLE_OUTINGS)
          .map(&:id)
      end.uniq
    end

    def build_suspicious_activities(workouts, current)
      activities = workouts.map do |workout|
        Allure::Stats::SuspiciousActivities::Activity.new(
          id: workout.id,
          sport_slug: workout.sport.slug,
          virtual: workout.sport.virtual?,
          recording: workout.recording?,
          started_at: workout.started_at,
          duration: workout.duration.to_i,
          distance: workout.distance.to_f,
          average_speed: workout.average_speed.to_f,
          contested_metrics: Array(workout.contested_metrics).freeze
        )
      end
      findings = Allure::Stats::SuspiciousActivities.call(activities, current_ids: current.map(&:id))
      by_id = current.index_by(&:id)
      findings.filter_map do |finding|
        workout = by_id[finding.id]
        SuspiciousActivity.new(workout:, reasons: finding.reasons).freeze if workout
      end.freeze
    end

    # The extra overlapping recordings let the duplicate check see a pair that
    # straddles New Year, while only workouts whose local start date is inside
    # the covered range feed the story itself.
    def workout_scope
      bounds = date_bounds(@covered_range)
      @user.workouts.includes(:user, :sport, equipments: :equipment_type)
        .where("workouts.started_at < ?", bounds.end)
        .ending_at_or_after(bounds.begin)
        .order(:started_at, :id)
    end

    def date_bounds(range)
      first = range.begin
      following = range.end + 1
      first_bound = @zone.local(first.year, first.month, first.day)
      following_bound = @zone.local(following.year, following.month, following.day)
      first_bound...following_bound
    end

    def local_date(time) = time.in_time_zone(@zone).to_date
  end
end
