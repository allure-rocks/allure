# frozen_string_literal: true

module Catalogs
  # Matches a catalog's courses against the existing activities
  # (docs/dev/CATALOGS.md §5): the candidate activities of every given course
  # are gathered once, deduplicated, kept to the catalog's practice place, and
  # one Segments::MatchWorkoutJob is enqueued per activity — never one per
  # course and activity. Without `segment_ids`, every live course is
  # backfilled (enabling the catalog). Each page re-enqueues the next, so a
  # large history never holds one long job.
  class BackfillJob < ApplicationJob
    BATCH_SIZE = 200

    queue_as :default

    discard_on ActiveJob::DeserializationError
    discard_on ActiveRecord::RecordNotFound

    def perform(catalog, segment_ids: nil, after_id: 0)
      return unless catalog.active?

      workouts = candidates(catalog, segment_ids).where("workouts.id > ?", after_id).order(:id).limit(BATCH_SIZE).to_a
      workouts.each do |workout|
        Segments::MatchWorkoutJob.perform_later(workout) if workout.practice_place == catalog.practice_place
      end

      self.class.perform_later(catalog, segment_ids:, after_id: workouts.last.id) if workouts.length == BATCH_SIZE
    end

    private

    def candidates(catalog, segment_ids)
      segments = catalog.segments.where(active: true)
      segments = segments.where(id: segment_ids) if segment_ids
      scopes = segments.map do |segment|
        Workout.where(id: Segments::CandidateQuery.for_segment(segment).unscope(:order).select(:id))
      end
      return Workout.none if scopes.empty?

      scopes.reduce(:or).includes(:sport)
    end
  end
end
