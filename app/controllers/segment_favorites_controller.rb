# frozen_string_literal: true

# One member's starred course (docs/dev/SEGMENTS.md §7.1): the Favoris tab's
# toggle. Creating is idempotent — a concurrent star wins the unique index and
# the course is starred either way — and denying an unreadable course is 404,
# never 403. The star submits out of band so the list keeps its scroll; the
# no-JavaScript form posts and redirects back to where it came from with its
# notice.
class SegmentFavoritesController < ApplicationController
  def create
    set_segment
    @segment.segment_favorites.create_or_find_by!(user: current_user)
    respond(favorited: true)
  end

  def destroy
    set_segment
    @segment.segment_favorites.find_by(user: current_user)&.destroy!
    respond(favorited: false)
  end

  private

  def set_segment
    @segment = Segment.find_by_short_id!(params[:segment_id])
    raise ActiveRecord::RecordNotFound unless @segment.viewable_by?(current_user)
  rescue ArgumentError
    raise ActiveRecord::RecordNotFound
  end

  # The star's own click answers with the star's markup, re-rendered: the
  # favorite-toggle controller swaps the wrapper in place
  # (app/frontend/controllers/favorite_toggle_controller.js), the list keeps its
  # scroll, and the form it gets back carries a fresh token. A plain form post
  # still redirects back with the notice.
  def respond(favorited:)
    if request.xhr?
      return render partial: "segments/favorite_button",
                    locals: { segment: @segment, favorited:, icon_only: icon_only?,
                              size: favorite_size, menu_item: favorite_menu_item? }
    end

    flash[:notice] = t("segments.favorite.#{favorited ? :create : :destroy}.success", name: @segment.name)
    redirect_back fallback_location: segments_path
  end

  def icon_only?
    ActiveModel::Type::Boolean.new.cast(params[:icon_only]) == true
  end

  def favorite_size
    params[:size] == "md" ? :md : :sm
  end

  def favorite_menu_item?
    ActiveModel::Type::Boolean.new.cast(params[:menu_item]) == true
  end
end
