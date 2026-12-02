# frozen_string_literal: true

# One member's starred course (docs/dev/SEGMENTS.md §7.1): the Favoris tab of
# the segment index. Private, never published or federated, and outside REST,
# MCP and webhooks. A favorite of an unreadable course simply never renders,
# since every read passes through the course's own visibility.
class SegmentFavorite < ApplicationRecord
  belongs_to :user, inverse_of: :segment_favorites
  belongs_to :segment, inverse_of: :segment_favorites

  validates :user_id, uniqueness: { scope: :segment_id }
end
