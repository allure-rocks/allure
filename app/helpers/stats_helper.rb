# frozen_string_literal: true

module StatsHelper
  # Formats an aggregate value by metric key in the viewer's unit system.
  # Nil-safe: a missing average (all-NULL inputs) renders as an em dash.
  def format_stat_value(key, value, sport: nil, row: nil)
    case key.to_sym
    when :total_workouts then format_decimal(value&.to_i)
    when :total_calories
      if value.to_i.zero? && row&.key?(:calories_recorded) && row[:calories_recorded].to_i.zero?
        "—"
      else
        format_decimal(value&.to_i)
      end
    when :total_distance, :average_distance
      value.to_f.zero? ? "—" : format_distance(value)
    when :total_duration, :average_duration then format_duration(value)
    when :total_ascent, :average_ascent, :total_descent, :average_descent then format_elevation(value)
    when :average_speed
      stat_distance_unrecorded?(row, value) ? "—" : format_speed(value)
    when :average_pace
      stat_distance_unrecorded?(row, value) ? "—" : format_pace(value, sport:)
    end
  end

  def stat_distance_unrecorded?(row, value)
    return value.to_f.zero? unless row&.key?(:total_distance)

    row[:total_distance].to_f.zero?
  end

  # The columns of the wide table (DESIGN.md §12.2): an average is no column
  # of its own but stands under its total, so each entry is a total and the
  # average it carries, if it has one.
  TABLE_AVERAGES = {
    total_distance: :average_distance, total_duration: :average_duration,
    total_ascent: :average_ascent, total_descent: :average_descent
  }.freeze
  TABLE_HEADERS = {
    total_workouts: "me.mix.metrics.workouts", total_distance: "me.mix.metrics.distance",
    total_duration: "me.mix.metrics.duration", total_calories: "workouts.show.metrics.calories",
    total_ascent: "workouts.show.metrics.ascent", total_descent: "workouts.show.metrics.descent",
    average_speed: "workouts.show.laps.speed", average_pace: "workouts.show.laps.pace"
  }.freeze

  def stat_table_columns(metric_keys)
    (metric_keys - TABLE_AVERAGES.values).map { |key| [ key, TABLE_AVERAGES[key] ] }
  end

  def stat_table_header(key)
    t(TABLE_HEADERS.fetch(key))
  end

  # The average under its total, only when the row counts several activities:
  # with one it repeats the total. Printed short, spoken in full.
  def stat_table_average(key, row, sport:)
    return unless key && row[:total_workouts].to_i > 1

    tag.div(class: "text-secondary small text-nowrap") { stat_average_content(key, row, sport:) }
  end

  # The phone list uses the same total and average, on one line. The average is
  # present only when the period contains several activities.
  def stat_list_value(key, row, sport:)
    average_key = TABLE_AVERAGES[key]
    total = format_stat_value(key, row[key], sport:, row:)
    return total unless average_key && row[:total_workouts].to_i > 1

    safe_join([
      total,
      tag.span(class: "stat-list-average text-secondary small") { stat_average_content(average_key, row, sport:) }
    ], " ")
  end

  def stat_average_content(key, row, sport:)
    value = format_stat_value(key, row[key], sport:, row:)
    tag.span("#{t("stats.average_short")} #{value}", aria: { hidden: true }) +
      tag.span("#{t("stats.metrics.#{key}")} : #{value}", class: "visually-hidden")
  end

  def format_stat_period(period, granularity)
    case granularity.to_s
    when "month" then I18n.l(period, format: :month_year)
    when "year" then period.year.to_s
    else I18n.l(period)
    end
  end
end
