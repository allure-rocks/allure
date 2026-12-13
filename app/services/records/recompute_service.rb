# frozen_string_literal: true

module Records
  # Recomputes the personal records for one (user, sport) scope: the seven
  # workout-column records, the biggest detected climb (`MC`), the
  # standard-distance effort records and the power-duration records. Winners
  # are index-backed single-row reads; a re-run is a no-op. NULL never wins (a
  # type with no candidate keeps no row); a genuine zero is a valid winner.
  # Ties break on the earlier start, then the earlier row, so the outcome is
  # deterministic.
  class RecomputeService
    TYPES = {
      "AP" => { column: :average_pace, direction: :min },
      "AS" => { column: :average_speed, direction: :max },
      "BP" => { column: :best_pace, direction: :min },
      "FD" => { column: :distance, direction: :max },
      "HA" => { column: :ascent, direction: :max },
      "LD" => { column: :moving_time, direction: :max },
      "MS" => { column: :max_speed, direction: :max }
    }.freeze
    MAX_CLIMB = "MC"
    # The two speed-quality types a power-led virtual sport never holds: its
    # speed is a game output, not the athlete's effort (docs/dev/POWER.md §6.3).
    SPEED_TYPES = %w[AS MS].freeze
    # The types read from a distance, a pace, a speed or an elevation: a
    # workout marked as carrying the game's own figures holds none of them
    # (docs/dev/VIRTUAL-PLATFORMS.md §7.3). `LD` (longest duration) stays, and
    # power records keep their own path.
    DISTANCE_TYPES = %w[AP AS BP FD HA MS].freeze

    # `announce: false` keeps a sweep silent: the record backfills must not
    # announce years of old outings (docs/dev/API.md).
    def initialize(user:, sport:, announce: true)
      @user = user
      @sport = sport
      @announce = announce
    end

    def call
      return unless @user && @sport

      # Two match jobs of the same account finishing together recompute the
      # same scope; serializing them here keeps the second from racing the
      # first on the unique (user, sport, type) rows.
      Record.transaction do
        Record.connection.execute(
          Record.sanitize_sql_array([ "SELECT pg_advisory_xact_lock(hashtext(?))", "records:#{@user.id}:#{@sport.id}" ])
        )
        TYPES.each do |type, config|
          recompute_type(type, config)
        end
        recompute_max_climb
        recompute_effort_records
        recompute_power_records
      end
    end

    private

    def recompute_type(type, config)
      winner = find_winner(config, distance_record: DISTANCE_TYPES.include?(type)) unless speed_type?(type)
      if winner
        upsert_record(type, winner, value: winner.public_send(config[:column]))
      else
        Record.where(user: @user, sport: @sport, record_type: type).delete_all
      end
    end

    # A power-led virtual sport keeps no speed-quality record; the read path
    # hides the type too (`Record.visible_type?`). `FD`, `HA`, `LD` and `MC`
    # stay: distance and elevation are volume records (docs/dev/POWER.md §6.3).
    def speed_type?(type)
      @sport.power_led? && SPEED_TYPES.include?(type)
    end

    # A workout whose figure an anomaly contests never holds that record
    # (docs/dev/WORKOUT.md): the second best takes its place. A manual entry
    # holds none: a typed figure counts in the totals, never as a record
    # (docs/dev/MANUAL-ENTRY.md).
    def find_winner(config, distance_record:)
      column = config[:column]
      direction = config[:direction] == :min ? :asc : :desc
      eligible = distance_record ? Workout.distance_records_eligible : Workout.records_eligible
      @user.workouts
        .merge(eligible)
        .where.not(origin: "manual")
        .where(sport: @sport)
        .where.not(column => nil)
        .where.not("? = ANY(contested_metrics)", column.to_s)
        .order(column => direction, started_at: :asc, id: :asc)
        .first
    end

    def upsert_record(type, workout, value:)
      record = Record.find_or_initialize_by(user: @user, sport: @sport, record_type: type)
      record.assign_attributes(workout:, workout_started_at: workout.started_at, value:)
      holder_changed = record.new_record? || record.workout_id_changed?
      record.save!
      announce(record) if holder_changed
    end

    def announce(record)
      Webhooks::Events.record_achieved(record) if @announce
    end

    # The winner is the workout holding the largest detected climb. Detected
    # laps are rebuilt asynchronously, so `Segments::MatchWorkoutJob` and
    # `Laps::BackfillJob` recompute records once the climbs are fresh. A credit
    # row competes with the single number it carries, `credited_max_climb`
    # (docs/dev/SHARED-ACTIVITIES.md); ties go to the earlier workout.
    def recompute_max_climb
      if @sport.records_elevation
        candidates = [ recorded_max_climb, credited_max_climb ].compact
        winner = candidates.min_by { |workout, value| [ -value, workout.started_at, workout.id ] }
        if winner
          upsert_record(MAX_CLIMB, winner.first, value: winner.last)
          return
        end
      end
      Record.where(user: @user, sport: @sport, record_type: MAX_CLIMB).delete_all
    end

    def recorded_max_climb
      climb = DetectedLap
        .joins(:workout)
        .where(source: "climb", workouts: { user_id: @user.id, sport_id: @sport.id, records_excluded: false, game_distance: false })
        .where.not(ascent: nil)
        .order(ascent: :desc, started_at: :asc, id: :asc)
        .includes(:workout)
        .first
      [ climb.workout, climb.ascent ] if climb
    end

    def credited_max_climb
      credit = @user.workouts.credit_rows_only
        .distance_records_eligible
        .where(sport: @sport)
        .where.not(credited_max_climb: nil)
        .order(credited_max_climb: :desc, started_at: :asc, id: :asc)
        .first
      [ credit, credit.credited_max_climb ] if credit
    end

    # A power-led virtual sport keeps no distance effort at all: the platform's
    # speed is a game output (docs/dev/POWER.md §6.3). The rows are deleted
    # whatever `best_efforts` still holds, so the record disappears even before
    # the best-efforts rebuild visits the workout. A sport with no effort
    # profile holds none either, whatever a former profile left behind.
    def recompute_effort_records
      return EffortRecord.where(user: @user, sport: @sport).delete_all if @sport.power_led?

      distance_keys = Allure::Gpx::BestEfforts.distances_for(@sport.slug).map(&:first)
      distance_keys.each { |distance_key| recompute_effort_record(distance_key) }
      prune_effort_records(distance_keys)
    end

    def prune_effort_records(distance_keys)
      scope = EffortRecord.where(user: @user, sport: @sport)
      scope = distance_keys.empty? ? scope : scope.where.not(distance_key: distance_keys)
      scope.delete_all
    end

    # A power record is the highest average power over one standard duration
    # among the athlete's power efforts (docs/dev/POWER.md §6.2). A workout its
    # owner excluded from records never holds one; a sport that does not record
    # power keeps no row at all.
    def recompute_power_records
      return PowerRecord.where(user: @user, sport: @sport).delete_all unless @sport.records_power

      Allure::Power::Efforts::DURATIONS.each { |duration| recompute_power_record(duration) }
    end

    def recompute_power_record(duration)
      winner = @user.power_efforts
        .where(sport: @sport, duration_key: duration.key)
        .where(workout_id: Workout.records_eligible.select(:id))
        .order(average_power: :desc, started_at: :asc, id: :asc)
        .includes(:workout)
        .first
      if winner
        record = PowerRecord.find_or_initialize_by(user: @user, sport: @sport, duration_key: duration.key)
        record.assign_attributes(
          workout: winner.workout,
          workout_started_at: winner.workout.started_at,
          duration_seconds: winner.duration_seconds,
          average_power: winner.average_power
        )
        # A holder change announces `record.achieved` with its `kind` and
        # duration, exactly as the classic and distance families do
        # (docs/dev/POWER.md §10).
        holder_changed = record.new_record? || record.workout_id_changed?
        record.save!
        announce(record) if holder_changed
      else
        PowerRecord.where(user: @user, sport: @sport, duration_key: duration.key).delete_all
      end
    end

    def recompute_effort_record(distance_key)
      winner = @user.best_efforts
        .where(sport: @sport, distance_key:, workout_id: Workout.distance_records_eligible.select(:id))
        .order(duration_seconds: :asc, started_at: :asc, id: :asc)
        .includes(:workout)
        .first
      if winner
        record = EffortRecord.find_or_initialize_by(user: @user, sport: @sport, distance_key:)
        record.assign_attributes(
          workout: winner.workout,
          workout_started_at: winner.workout.started_at,
          distance_meters: winner.distance_meters,
          duration_seconds: winner.duration_seconds
        )
        holder_changed = record.new_record? || record.workout_id_changed?
        record.save!
        announce(record) if holder_changed
      else
        EffortRecord.where(user: @user, sport: @sport, distance_key:).delete_all
      end
    end
  end
end
