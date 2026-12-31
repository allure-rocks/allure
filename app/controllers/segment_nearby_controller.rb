# frozen_string_literal: true

# The nearby read behind the Découvrir tab's « around your places » list
# (docs/dev/SEGMENTS.md §7.1): a Turbo Frame holding the list page, or the
# bbox fallback the map drives when the viewer holds no anchored workout. The
# computed distance orders the rows and is never rendered, and the requested
# bbox is never stored or logged: it is a read parameter, nothing more.
class SegmentNearbyController < ApplicationController
  include BboxParam
  include MemberPagination

  def index
    bbox = parse_bbox
    # No bbox at all is the anchored case; a present but malformed one is a
    # client error, like the discover map's own read.
    return head :bad_request if params[:bbox].present? && bbox.nil?

    nearby = Segments::NearbyQuery.new(viewer: current_user, bbox:).call
    # The rows carry a raw aliased select the count cannot wrap; the total is
    # read without it.
    @pagy, @segments = member_pagy(nearby, limit: 20, count: nearby.unscope(:select).count)
    @anchored = Segments::NearbyQuery.new(viewer: current_user).anchors.any?
    @favorite_ids = Set.new(current_user.segment_favorites.where(segment_id: @segments.map(&:id)).pluck(:segment_id))

    response.headers["Cache-Control"] = "private, no-store"
    render partial: "segments/nearby_frame", locals: { segments: @segments, pagy: @pagy, anchored: @anchored }
  end
end
