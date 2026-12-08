# frozen_string_literal: true

module PowerEfforts
  # Bounded, resumable power-effort rebuild for the existing recordings of a
  # sport that records power. The stored track points are enough: no original
  # file and no re-analysis are needed (docs/dev/POWER.md §11). Records are
  # recomputed once per affected (user, sport) at the end of each batch, with
  # `announce: false` so a sweep replays no webhook.
  class BackfillJob < ApplicationJob
    BATCH_SIZE = 100

    queue_as :default

    retry_on ActiveRecord::Deadlocked, ActiveRecord::ConnectionNotEstablished,
             ActiveRecord::SerializationFailure, wait: :polynomially_longer, attempts: 5

    class << self
      # Only a recording of a sport that records power can hold a curve. A
      # credit row's points carry the source rider's watts and a manual entry
      # has no points at all (docs/dev/POWER.md §6.4).
      def pending_scope(sport_slug: nil)
        scope = Workout.recordings
          .joins(:sport)
          .where(sports: { records_power: true })
          .where("workouts.power_efforts_version < ?", Allure::Power::Efforts::VERSION)
        sport_slug.present? ? scope.where(sports: { slug: sport_slug }) : scope
      end
    end

    def perform(after_id: 0, sport_slug: nil)
      scope = self.class.pending_scope(sport_slug:).where("workouts.id > ?", after_id)
      workouts = scope.includes(:sport).order("workouts.id").limit(BATCH_SIZE).to_a
      pairs = []
      workouts.each do |workout|
        PowerEfforts::Rebuild.new(workout:, context: "backfill").call
        pairs << [ workout.user_id, workout.sport_id ]
      end

      recompute_records(pairs)

      last_id = workouts.last&.id
      self.class.perform_later(after_id: last_id, sport_slug:) if workouts.length == BATCH_SIZE
    end

    private

    def recompute_records(pairs)
      pairs.uniq.each do |user_id, sport_id|
        user = User.find_by(id: user_id)
        sport = Sport.find_by(id: sport_id)
        Records::RecomputeService.new(user:, sport:, announce: false).call if user && sport
      end
    end
  end
end
