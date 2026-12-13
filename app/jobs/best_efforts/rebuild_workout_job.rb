# frozen_string_literal: true

module BestEfforts
  # Rebuilds one workout's standard-distance efforts from its stored track
  # after a flag that gates them changed, then refreshes the records they feed
  # (docs/dev/VIRTUAL-PLATFORMS.md §7.3). The track is immutable, so a re-run
  # replaces the same rows.
  class RebuildWorkoutJob < ApplicationJob
    queue_as :default

    retry_on ActiveRecord::Deadlocked, ActiveRecord::ConnectionNotEstablished,
             ActiveRecord::SerializationFailure, wait: :polynomially_longer, attempts: 5
    discard_on ActiveRecord::RecordNotFound

    def perform(workout)
      BestEfforts::Rebuild.new(workout:, context: "records").call
      Records::RecomputeService.new(user: workout.user, sport: workout.sport).call
    end
  end
end
