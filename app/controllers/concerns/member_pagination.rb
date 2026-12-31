# frozen_string_literal: true

# Pagy for member lists. The wrapper keeps Pagy's arguments and return value,
# but stops an out-of-range HTML GET/HEAD before the action can render. Loader
# and Turbo Frame requests keep their empty-page contract.
module MemberPagination
  extend ActiveSupport::Concern
  include Pagy::Method

  class PageBeyondLast < StandardError
    attr_reader :pagy

    def initialize(pagy)
      @pagy = pagy
      super()
    end
  end
  private_constant :PageBeyondLast

  included do
    rescue_from PageBeyondLast, with: :redirect_to_last_member_page
  end

  private

  def member_pagy(...)
    result = pagy(...)
    pagy = result.is_a?(Array) ? result.first : result
    raise PageBeyondLast.new(pagy) if member_pagination_redirect?(pagy)

    result
  end

  def member_pagination_redirect?(pagy)
    signed_in? &&
      (request.get? || request.head?) &&
      request.format.html? &&
      request.headers["X-Requested-With"] != "XMLHttpRequest" &&
      request.headers["Turbo-Frame"].blank? &&
      pagy.respond_to?(:page) &&
      pagy.page > pagy.last &&
      pagy.count.to_i.positive?
  end

  def redirect_to_last_member_page(error)
    flash.keep
    redirect_to member_pagination_last_page_url(error.pagy), status: :found
  end

  def member_pagination_last_page_url(pagy)
    page_key = pagy.options[:page_key]
    query = request.query_parameters.to_h.except(page_key).merge(page_key => pagy.last)
    "#{request.path}?#{query.to_query}"
  end
end
