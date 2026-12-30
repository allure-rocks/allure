# frozen_string_literal: true

module Segments
  # A detected loop without a single effort carries no information: it was
  # created and never matched, or every workout that ran it has released it or
  # is gone. A loop the owner renamed is not derived data any more: it is kept
  # until the owner removes it (docs/dev/SEGMENTS.md). The owner lock serializes
  # the sweep with the account's match jobs, and rows are locked and re-read
  # before the delete: a rename or an effort committed meanwhile is never
  # destroyed.
  class OrphanLoops
    def self.sweep(owner)
      owner.with_lock do
        ids = Segment.where(user_id: owner.id, kind: "loop").where.missing(:segment_efforts).ids
        Segment.where(id: ids).lock("FOR UPDATE").find_each do |segment|
          next if segment.renamed?

          segment.destroy! if segment.segment_efforts.empty?
        end
      end
    end
  end
end
