# frozen_string_literal: true

module Allure
  module Insights
    # One thing worth telling about a year: `display` is the sentence the member
    # reads, and `workout_ids` the outings it is about, when it is about
    # particular ones.
    YearFact = Data.define(:id, :kind, :display, :value, :workout_ids, :weight)
  end
end
