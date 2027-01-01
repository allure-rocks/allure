# frozen_string_literal: true

module Stats
  # What the shared year image says (docs/dev/YEAR-REVIEW.md §4): the year's
  # totals, its sports and its monthly rhythm, already translated and formatted
  # for Stats::YearReviewImage. The file leaves Allure for good, so this reads
  # only aggregates from the review — never a workout, a title, a date, a
  # place, another person, a track or a piece of equipment.
  class YearReviewCard
    SPORTS = 3

    # +view+ formats as the story's screens do (WorkoutsHelper and
    # YearReviewsHelper). +account_name+ prints the owner's display name.
    def initialize(review:, user:, view:, account_name: true)
      @review = review
      @user = user
      @view = view
      @account_name = account_name
    end

    def content
      Stats::YearReviewImage::Content.new(
        year: @review.year,
        headline: translate("headline"),
        subtitle: (translate("so_far") if @review.in_progress?),
        account_name: (@user.display_name if @account_name),
        figures:,
        sports:,
        months: month_ratios,
        comparison:,
        notice: translate("notice"),
        brand_line: translate("brand_line")
      )
    end

    private

    def translate(key, **options) = I18n.t("year_review.card.#{key}", **options)

    def totals = @review.totals
    def units = @user.unit_system

    # Distance leads; a year without any (a gym, a pool without a length)
    # leads with its moving time, or else with the workouts alone. A figure of
    # zero is left out rather than shown.
    def figures
      distance = figure(@view.format_distance(totals.distance, unit_system: units), "distance") if totals.distance.positive?
      time = figure(@view.format_duration_human(totals.moving_time), "moving_time") if totals.moving_time.positive?
      ascent = figure(@view.format_elevation(totals.ascent, unit_system: units), "ascent") if totals.ascent.positive?
      workouts = { value: @view.format_decimal(totals.workouts), label: translate("workouts", count: totals.workouts) }

      (distance ? [ distance, workouts, ascent, time ] : [ time, workouts, ascent ]).compact
    end

    def figure(value, key) = { value:, label: translate(key) }

    def sports
      @review.sports.select { |row| row.moving_time.positive? }.first(SPORTS).map do |row|
        {
          label: @view.sport_display_name(row.sport),
          share: row.moving_time_share.clamp(0.0, 1.0),
          share_label: @view.year_review_percentage(row.moving_time_share)
        }
      end
    end

    # Each month against the fullest one, by moving time (by workouts for a
    # year without any).
    def month_ratios
      metric = totals.moving_time.positive? ? :moving_time : :workouts
      values = @review.months.map { |month| month.public_send(metric).to_f }
      highest = values.max
      values.map { |value| highest.positive? ? (value / highest).clamp(0.0, 1.0) : 0.0 }
    end

    # The distance screen's own sentence, when that screen exists.
    def comparison
      return unless totals.distance.positive?

      @view.year_review_comparison_sentence(@review.previous_year.comparisons.distance, unit_system: units)
    end
  end
end
