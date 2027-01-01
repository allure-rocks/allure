# frozen_string_literal: true

# A year with something notable to tell (docs/dev/YEAR-REVIEW.md §5.7): one
# outing holding most of the year's ascent, among enough runs to make it a share.
module YearFactHelpers
  def create_notable_year(user, year: 2025, sport: catalog_sport("running"))
    Array.new(5) do |index|
      create(:workout, user:, sport:, started_at: Time.utc(year, 3, 1 + (index * 7), 10), distance: 10_000,
                       ascent: index.zero? ? 1_800 : 100, duration: 3_600, moving_time: 3_600, pause_time: 0)
    end
  end
end

RSpec.configure do |config|
  config.include YearFactHelpers
end
