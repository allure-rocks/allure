# frozen_string_literal: true

module PowerEfforts
  # Rebuilds every power-duration effort for one workout from its stored track
  # points (docs/dev/POWER.md §6.2). Deterministic and idempotent: tracks are
  # immutable, so a re-run replaces the same rows and stamps
  # `workouts.power_efforts_version`.
  #
  # The pure `compute` step can run before the caller's transaction, while
  # `persist` stays inside it (import, reanalysis, or backfill).
  class Rebuild
    class << self
      # Pure Ruby over the analyzer's in-memory segment metrics or the stored
      # track segments. Never touches the database. A sport that does not
      # record power yields none, and a recording without a reading yields none
      # either; `persist([])` clears the rows it may still hold.
      def compute(sport:, segments:, workout_started_at:, context: "backfill")
        measure(:compute, context) do
          next [] unless sport.records_power
          next [] if segments.empty?

          Allure::Power::Efforts.find(segments:, workout_started_at:)
        end
      end

      # Times one phase on the Prometheus histogram without ever letting a
      # metrics failure change the domain result.
      def measure(phase, context)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        yield
      ensure
        observe(phase, context, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      end

      private

      def observe(phase, context, seconds)
        Metrics::Schema.define!
        Yabeda.allure.power_efforts_rebuild_duration_seconds.measure(
          { phase: phase.to_s, context: context.to_s }, seconds
        )
      rescue StandardError => error
        Rails.error.report(error, handled: true, context: { component: name, phase: phase.to_s })
      end
    end

    def initialize(workout:, context: "backfill")
      @workout = workout
      @context = context.to_s
    end

    # A credit row has no power effort: its points carry the source rider's
    # watts, so a copy would credit the participant with someone else's effort
    # (docs/dev/POWER.md §6.4). A manual entry has no points at all.
    def call
      return [] unless @workout.recording?

      track = @workout.track_workout
      return [] unless track

      efforts = self.class.compute(
        sport: @workout.sport,
        segments: track.track_segments.reload,
        workout_started_at: track.started_at,
        context: @context
      )
      persist(efforts)
      efforts
    end

    # Persists precomputed efforts. Must run inside the caller's transaction.
    def persist(efforts)
      self.class.measure(:persist, @context) do
        PowerEffort.transaction do
          @workout.power_efforts.delete_all
          efforts.each do |effort|
            @workout.power_efforts.create!(
              user: @workout.user,
              sport: @workout.sport,
              duration_key: effort.duration_key,
              duration_seconds: effort.duration_seconds,
              average_power: effort.average_power,
              started_at: effort.started_at,
              start_offset_meters: effort.start_offset_meters,
              end_offset_meters: effort.end_offset_meters
            )
          end
          @workout.update_columns(power_efforts_version: Allure::Power::Efforts::VERSION)
        end
      end
    end
  end
end
