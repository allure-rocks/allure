# frozen_string_literal: true

# Before any thread draws text: see Allure::Stats::YearReviewImage::Fonts.
Rails.application.config.to_prepare do
  Allure::Stats::YearReviewImage::Fonts.register
end
