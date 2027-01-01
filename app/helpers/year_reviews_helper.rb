# frozen_string_literal: true

# Server-side presentation for the owner-only year story. Every figure is
# formatted here or through the shared workout/record helpers before it reaches
# the HTML; the browser only navigates and animates the already-rendered screens.
module YearReviewsHelper
  SCREEN_DURATIONS = {
    "opening" => 9_000,
    "distance" => 8_000,
    "elevation" => 8_000,
    "time" => 10_000,
    "sports" => 9_000,
    "months" => 10_000,
    "outing" => 10_000,
    "records" => 10_000,
    "recap" => 12_000
  }.freeze
  FEATURED_RECORD_LIMIT = 5
  # A previous total under this, in metres, is too little to compare with.
  TINY_PREVIOUS = { distance: 10_000.0, ascent: 100.0 }.freeze
  # A ratio this close to a whole number is told as that number (« almost
  # twice », « just over twice »), and as exactly it within the second margin.
  NEARLY_WHOLE = 0.15
  EXACTLY_WHOLE = 0.025

  def year_review_screens(review) = review.screens

  def year_review_screen_duration(name) = SCREEN_DURATIONS.fetch(name)

  def year_review_date(value, format: :long)
    Allure::Insights::YearFacts.day_text(value, format:, locale: I18n.locale)
  end

  def year_review_screen_name(name) = t("year_review.screen_names.#{name}")

  def year_review_plural(key, count, **options)
    t("year_review.#{key}", count:, formatted_count: format_decimal(count), **options)
  end

  def year_review_figure(name, value, formatted, class_name: "year-review__figure", format: nil)
    data = { year_review_target: "figure", figure: name, value: value }
    data[:format] = format if format
    tag.span(formatted, class: class_name, data:)
  end

  def year_review_ratio(comparison) = year_review_ratio_value(comparison.ratio)

  def year_review_ratio_value(ratio)
    rounded = ratio >= 10 ? ratio.round : ratio.round(1)
    return format_decimal(rounded.to_i) if rounded == rounded.to_i

    format_decimal(rounded, precision: 1)
  end

  # One whole sentence. Each kind of reference has its own patterns, and each
  # reference one +subject+ written in the grammatical form those patterns ask
  # for in that language.
  def year_review_reference_comparison(comparison)
    kind = Allure::Stats::ReferenceComparisons.kind(comparison.key)
    variant, values = year_review_reference_variant(comparison)

    t("year_review.references.patterns.#{kind}.#{variant}",
      subject: t("year_review.references.subjects.#{comparison.key}"), **values)
  end

  # A percentage says little against next to nothing, or once the figure has
  # more than doubled: then the previous figure is given alone, or the number of
  # times it has been multiplied by.
  def year_review_comparison_sentence(comparison, metric: :distance, unit_system: current_user&.unit_system || "metric")
    return if comparison.direction == :none

    previous = if metric == :ascent
      format_elevation(comparison.previous, unit_system:)
    else
      format_distance(comparison.previous, unit_system:)
    end
    if comparison.previous < TINY_PREVIOUS.fetch(metric)
      t("year_review.comparison.from_little", previous:)
    elsif comparison.direction == :up && comparison.percent > 100
      times = year_review_times(year_review_ratio_value(comparison.current / comparison.previous))
      t("year_review.comparison.times", times:, previous:)
    else
      t("year_review.comparison.#{comparison.direction}",
        percent: number_to_percentage(comparison.percent.to_f.abs, precision: 0), previous:)
    end
  end

  def year_review_percentage(ratio)
    number_to_percentage(ratio * 100, precision: 0)
  end

  def year_review_weekdays
    names = t("date.abbr_day_names")
    order = current_user.week_start == "sunday" ? [ 0, 1, 2, 3, 4, 5, 6 ] : [ 1, 2, 3, 4, 5, 6, 0 ]
    order.map { |weekday| names.fetch(weekday) }
  end

  # Nil cells pad the first and last week. Active Day values stay in their real
  # calendar order and the grid always covers the whole year, including the
  # not-yet-covered tail of a live year.
  def year_review_day_cells(review)
    first_wday = current_user.week_start == "sunday" ? 0 : 1
    offset = (review.days.first.date.wday - first_wday) % 7
    cells = Array.new(offset) + review.days
    cells + Array.new((-cells.length) % 7)
  end

  def year_review_calendar_weeks(review)
    year_review_day_cells(review).each_slice(7).to_a
  end

  # Phones read twelve compact month blocks instead of 53 tall week rows.
  def year_review_month_calendar(review)
    first_wday = current_user.week_start == "sunday" ? 0 : 1
    review.days.group_by { |day| day.date.month }.map do |month, days|
      offset = (days.first.date.wday - first_wday) % 7
      cells = Array.new(offset) + days
      cells += Array.new((-cells.length) % 7)
      { month:, name: t("date.abbr_month_names").fetch(month), cells: }
    end
  end

  def year_review_day_level(day) = [ day.workouts, 4 ].min

  def year_review_day_label(review, day)
    date = year_review_date(day.date)
    return t("year_review.time.day_future", date:) if day.date > review.covered_range.end
    return t("year_review.time.day_empty", date:) unless day.workouts.positive?

    facts = [ year_review_plural("counts.workouts", day.workouts) ]
    facts << format_distance(day.distance) if day.distance.positive?
    facts << format_duration_human(day.moving_time) if day.moving_time.positive?
    "#{date} — #{facts.join(' · ')}"
  end

  # The month curve and its sentence read the same rows: moving time, or the
  # workout count for a year without any.
  def year_review_month_rows(review)
    metric = review.totals.moving_time.positive? ? :moving_time : :workouts
    review.months.map do |month|
      value = month.public_send(metric)
      {
        month: month,
        metric: metric,
        value: value,
        name: t("date.month_names").fetch(month.month),
        short_name: t("date.abbr_month_names").fetch(month.month),
        formatted_value: value.zero? ? "—" : (metric == :moving_time ? format_duration_human(value) : format_decimal(value)),
        workouts: year_review_plural("counts.workouts", month.workouts),
        distance: format_distance(month.distance),
        busiest: review.busiest_month&.month == month.month
      }
    end
  end

  # The highest point of the curve; the earliest month on a tie.
  def year_review_peak_month(rows) = rows.max_by { |row| row[:value] }

  def year_review_month_peak_sentence(peak)
    key = peak[:metric] == :moving_time ? "time" : "workouts"
    key = "#{key}_without_distance" unless peak[:month].distance.positive?
    values = peak.slice(:workouts, :distance).merge(month: peak[:name])
    values[:time] = peak[:formatted_value] if peak[:metric] == :moving_time

    t("year_review.months.peak.#{key}", **values)
  end

  def year_review_month_metric_label(review)
    t("year_review.months.#{review.totals.moving_time.positive? ? 'moving_time' : 'workouts'}")
  end

  def year_review_records(review)
    @year_review_records ||= (review.records.classic + review.records.efforts + review.records.power)
      .sort_by { |record| [ record.workout_started_at, record.id ] }.reverse.freeze
  end

  def year_review_record_kind(record)
    return "effort" if record.is_a?(EffortRecord)
    return "power" if record.is_a?(PowerRecord)

    "classic"
  end

  # Round-robin across record kinds, then across sports and labels. This keeps
  # five power durations from the same workout from filling the whole screen.
  def year_review_featured_records(review, limit: FEATURED_RECORD_LIMIT)
    groups = year_review_records(review).group_by { |record| year_review_record_kind(record) }
    selected = []
    used = {}

    loop do
      added = false
      groups.sort_by { |_kind, rows| -rows.first.workout_started_at.to_i }.each do |_kind, rows|
        record = rows.find do |candidate|
          identity = [ year_review_record_kind(candidate), candidate.sport_id, record_label(candidate) ]
          !used[identity]
        end
        next unless record

        identity = [ year_review_record_kind(record), record.sport_id, record_label(record) ]
        used[identity] = true
        selected << record
        added = true
        break if selected.length >= limit
      end
      break if !added || selected.length >= limit
    end

    selected
  end

  def year_review_record_raw_value(record)
    return record.duration_seconds if record.is_a?(EffortRecord)
    return record.average_power if record.is_a?(PowerRecord)

    record.value
  end

  def year_review_track(workout)
    @year_review_tracks ||= {}
    return @year_review_tracks[workout.id] if @year_review_tracks.key?(workout.id)

    @year_review_tracks[workout.id] = Allure::YearReview::Track.new(workout).call
  end

  private

  # The pattern to use and its figure: a share below one, a phrase of its own
  # around one and at two, otherwise « %{times} » as words or a decimal.
  def year_review_reference_variant(comparison)
    ratio = comparison.ratio
    whole = ratio.round
    gap = ratio - whole
    near = whole.positive? && gap.abs <= NEARLY_WHOLE

    if ratio < 1 && !near
      percent = number_to_percentage([ (ratio * 100).round, 1 ].max, precision: 0)
      return [ :share, { percent: } ]
    end

    qualifier = (gap.negative? ? :almost : :over) if near && gap.abs > EXACTLY_WHOLE
    return [ { almost: :almost_once, over: :over_once }.fetch(qualifier, :once), {} ] if near && whole == 1
    return [ :twice, {} ] if near && whole == 2 && !qualifier

    times = near ? year_review_whole_times(whole) : year_review_times(year_review_ratio(comparison))
    times = t("year_review.references.times.#{qualifier}", times:) if qualifier
    [ :multiple, { times: } ]
  end

  # « twice » to « ten times » in words; digits beyond.
  def year_review_whole_times(count)
    t("year_review.references.times.whole")[count - 2] || year_review_times(format_decimal(count))
  end

  def year_review_times(ratio) = t("year_review.references.times.number", ratio:)
end
