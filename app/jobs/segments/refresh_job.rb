# frozen_string_literal: true

module Segments
  # Refreshes the segments a deleted workout had efforts on
  # (docs/dev/SHARED-ACTIVITIES.md). Deleting a workout cascades its efforts away; without this, the
  # segments' counters and personal-best flags kept counting them. A segment
  # deleted in the meantime is simply skipped. Afterwards, detected loops are
  # swept for their owners so a loop left without efforts is removed at once.
  class RefreshJob < ApplicationJob
    queue_as :default

    retry_on ActiveRecord::Deadlocked, ActiveRecord::ConnectionNotEstablished,
             wait: :polynomially_longer, attempts: 5

    def perform(segment_ids)
      segments = Segment.where(id: segment_ids)
      segments.find_each { |segment| Segments::Refresh.call(segment) }
      # The deleted workout may have been the last one on a detected loop.
      User.where(id: segments.where(kind: "loop", catalog_id: nil).select(:user_id))
        .find_each { |owner| OrphanLoops.sweep(owner) }
    end
  end
end
