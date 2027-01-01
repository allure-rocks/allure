# frozen_string_literal: true

module Stats
  # The one fact each screen of a member's year review tells
  # (docs/dev/YEAR-REVIEW.md §5). Owner-scoped and read-only.
  class YearHighlights
    # +review+ is the story's Stats::YearReview value when the caller has it.
    def initialize(user:, year:, today:, review: nil, locale: nil)
      @user = user
      @year = Integer(year)
      @today = today.to_date
      @review = review
      @locale = locale
    end

    # { screen name => Allure::Insights::YearFact }, without the screens that
    # have nothing notable.
    def call
      facts = YearFacts.new(user: @user, year: @year, today: @today, locale: @locale).call.facts
      review = @review || YearReview.new(user: @user, year: @year, today: @today).call
      Allure::Insights::YearHighlights.call(facts, screens: review.screens,
                                                   outing_id: review.highlights.outing_of_the_year&.id)
    end
  end
end
