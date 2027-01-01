# frozen_string_literal: true

# The signed-in owner's private, full-screen year story, and the image of it
# they may choose to share. There is no account or workout identifier in these
# routes: every figure comes from current_user only.
class YearReviewsController < ApplicationController
  # A preview is drawn for each choice in the share sheet, so a minute of trying
  # every format, style and name setting stays well under this.
  IMAGE_REQUESTS_PER_MINUTE = 60

  layout -> { helpers.hotwire_native_app? ? "application" : "year_review" }

  before_action :prevent_story_caching
  before_action :set_image_options, only: :image
  rate_limit to: IMAGE_REQUESTS_PER_MINUTE, within: 1.minute, only: :image, by: -> { current_user.id },
    name: "year-review-image", with: -> { head :too_many_requests }
  before_action :set_review

  def show
    @facts = Stats::YearHighlights.new(user: current_user, year: @review.year, today: viewer_today, review: @review,
                                       locale: I18n.locale).call
  end

  def image
    content = Stats::YearReviewCard.new(review: @review, user: current_user, view: helpers,
      account_name: @account_name).content

    send_data Stats::YearReviewImage.new(content:, format: @image_format, style: @image_style).call,
      type: "image/png",
      filename: "allure-#{@review.year}-#{@image_format}.png",
      disposition: params[:preview] == "1" ? "inline" : "attachment"
  end

  private

  def prevent_story_caching
    response.headers["Cache-Control"] = "private, no-store"
  end

  # +format_name+ because +format+ is Rails' own. An unknown value is a page
  # that does not exist; an absent one takes the first choice.
  def set_image_options
    @image_format = params.fetch(:format_name, Stats::YearReviewImage::FORMATS.first)
    @image_style = params.fetch(:style, Stats::YearReviewImage::STYLES.first)
    name = params.fetch(:name, "1")
    raise ActiveRecord::RecordNotFound unless Stats::YearReviewImage::FORMATS.include?(@image_format) &&
      Stats::YearReviewImage::STYLES.include?(@image_style) && %w[0 1].include?(name)

    @account_name = name == "1"
  end

  def set_review
    year = params[:year].to_i
    raise ActiveRecord::RecordNotFound if year > viewer_today.year

    @review = Stats::YearReview.new(user: current_user, year:, today: viewer_today).call
    raise ActiveRecord::RecordNotFound if @review.empty?
  end
end
