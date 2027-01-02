# frozen_string_literal: true

module Workouts
  # The owner-only context of one workout (docs/dev/MCP.md §5.1, AI.md §3.1):
  # every figure Allure derives from it, its equipment and record set, its laps,
  # splits and efforts, the four weeks before and — for the assistant, on
  # request — the year before. Built from the REST serializers and the services
  # the web uses, so a metric has one implementation.
  #
  # `AllureMcp::Tools::GetWorkoutContext` adds the token's location level, the
  # optional measurement series and the optional geometry; the assistant reads
  # the same object, geometry off, to compute its facts.
  #
  # The caller loads the workout with its owner (`user:`) and the associations
  # the sections read; this object never checks ownership.
  class ContextPayload
    UNITS = {
      distance: "m",
      elevation: "m",
      ascent: "m",
      time: "s",
      speed: "m/s",
      pace: "s per pace_basis_metres",
      grade: "%",
      grade_adjusted_pace: "s/km",
      heart_rate: "bpm",
      cadence: "per minute (revolutions, strokes or steps, as the device records)",
      power: "W",
      calories: "kcal",
      timestamps: "RFC 3339, UTC"
    }.freeze
    DETECTED_LAPS_PER_SOURCE = 50
    MAX_SPLITS = 60
    TRAINING_WINDOW = 28.days
    RECENT_SAME_SPORT = 5
    # The assistant's comparisons (AI.md §3.3): one year of the same sport, a
    # single bounded `pluck` per section, never a point or a coordinate.
    HISTORY_WINDOW = 365.days
    # The names the summary may use (AI.md §3.3): a confirmed participation,
    # never a suggestion, and a bounded list a small model can read.
    COMPANION_LIMIT = 6
    # A name sits on one line of the facts table the model reads: no control
    # character, no column separator, and no more than an account's own
    # display name allows (AI.md §3.1). A remote actor's name is validated by
    # nothing.
    COMPANION_NAME_LIMIT = 60

    class << self
      def account(user)
        { unit_system: user.unit_system, time_zone: user.time_zone, week_start: user.week_start }
      end

      def local_time(user, time)
        zone = Time.find_zone(user.time_zone) || Time.zone
        time&.in_time_zone(zone)&.iso8601
      end

      def number(value) = Api::Rest::V1::Formats.number(value)
      def time(value) = Api::Rest::V1::Formats.time(value)

      # Seconds per pace basis (1 km, or 500 m for rowing), from a speed.
      def pace(speed, sport)
        speed = speed.to_f
        return unless speed.positive?

        ((sport.pace_basis_metres || 1_000) / speed).round
      end

      # The compact row of list_workouts and the training context.
      def summary(workout, user)
        {
          id: workout.to_param,
          title: workout.title,
          sport: workout.sport.slug,
          commute: workout.commute,
          started_at: time(workout.started_at),
          local_start: local_time(user, workout.started_at),
          distance: number(workout.distance),
          game_distance: workout.game_distance?,
          elapsed_time: workout.duration,
          moving_time: workout.moving_time,
          ascent: workout.game_figure?(:ascent) ? nil : number(workout.ascent),
          average_speed: workout.game_figure?(:average_speed) ? nil : number(workout.average_speed),
          average_pace: workout.game_figure?(:average_pace) ? nil : pace(workout.average_speed, workout.sport),
          average_heart_rate: workout.average_heart_rate,
          average_power: workout.average_power,
          places: Array(workout.places).filter_map { it["name"] if it.is_a?(Hash) },
          # `credit`: another account recorded it; metrics only, no track
          # (docs/dev/SHARED-ACTIVITIES.md). `manual`: typed in by hand, no track
          # and no sensor series (docs/dev/MANUAL-ENTRY.md).
          origin: workout.origin
        }
      end
    end

    attr_reader :workout, :user

    def initialize(workout, user:)
      @workout = workout
      @user = user
    end

    def call(include_laps: true, include_splits: true, split_distance: nil, include_efforts: true,
             include_training: true, include_history: false, include_companions: false)
      body = {
        account: self.class.account(user),
        units: UNITS,
        workout: workout_section,
        equipment: workout.equipments.map { Api::Rest::V1::CatalogSerializers.equipment(it) },
        records_set: records_set
      }
      body[:laps] = laps if include_laps
      body[:splits] = splits(split_distance) if include_splits && !workout.game_distance?
      if include_efforts
        body[:best_efforts] = best_efforts
        body[:power_efforts] = power_efforts
        body[:segment_efforts] = segment_efforts
      end
      body[:training] = training if include_training
      body[:history] = history if include_history
      body[:companions] = companions if include_companions
      body
    end

    private

    def workout_section
      serialized = Api::Rest::V1::WorkoutSerializer.new(workout, detail: true).as_json
      links = serialized.delete(:links)
      sport = workout.sport
      serialized = without_game_figures(
        serialized.merge(
          web_url: links[:web],
          local_start: local_time(workout.started_at),
          sport_details: {
            slug: sport.slug,
            name: I18n.t("sports.#{sport.slug}", locale: :en, default: sport.label),
            family: sport.colour_group,
            virtual: sport.virtual,
            pace_basis_metres: sport.pace_basis_metres || 1_000,
            pace_speed_display: sport.pace_speed_display
          },
          average_pace: pace(workout.average_speed, sport),
          elevation_filter: workout.elevation_filter
        )
      )
      serialized[:plausible_values] = serialized[:plausible_values].except("max_speed") if workout.game_distance?
      serialized
    end

    # Facts about the athlete come from this context: leave out the game's
    # figures, while the REST API keeps the raw figures beside the flag.
    def without_game_figures(row)
      return row unless workout.game_distance?

      row.except(*Workout::GAME_DISTANCE_HIDDEN_METRIC_KEYS)
    end

    # The records this workout holds today: classic records (value in the SI
    # unit of `metric`; a pace is seconds per kilometre), best-effort records
    # per standard distance and power records per standard duration
    # (docs/dev/POWER.md §9).
    def records_set
      classic = workout.records.includes(:sport).order(:record_type).map do |record|
        { sport: record.sport.slug, type: record.record_type, metric: Record::METRIC_KEYS[record.record_type],
          value: number(record.value) }
      end
      efforts = workout.effort_records.includes(:sport).order(:distance_meters).map do |record|
        { sport: record.sport.slug, distance_key: record.distance_key, distance: number(record.distance_meters),
          elapsed_time: record.duration_seconds }
      end
      powers = workout.power_records.includes(:sport).order(:duration_seconds).map do |record|
        { sport: record.sport.slug, duration_key: record.duration_key, duration: record.duration_seconds,
          average_power: record.average_power }
      end
      { records: classic, best_effort_records: efforts, power_records: powers }
    end

    def laps
      recorded = workout.laps.order(:number).map do |lap|
        without_game_figures(Api::Rest::V1::LapSerializers.recorded(lap).compact)
      end
      detected = workout.shown_detected_laps.chronological.to_a.group_by(&:source)
      truncated = detected.select { |_source, rows| rows.size > DETECTED_LAPS_PER_SOURCE }.keys
      {
        recorded:,
        detected: detected.transform_values do |rows|
          rows.first(DETECTED_LAPS_PER_SOURCE).map do |lap|
            without_game_figures(Api::Rest::V1::LapSerializers.detected(lap).except(:source).compact)
          end
        end,
        truncated_sources: truncated
      }
    end

    def splits(requested)
      distance = requested || automatic_split_distance
      rows = Workouts::SplitsService.new(workout:, interval: distance).call
      {
        distance:,
        rows: rows.first(MAX_SPLITS).map { Api::Rest::V1::LapSerializers.split(it).compact },
        truncated: rows.size > MAX_SPLITS
      }
    end

    def automatic_split_distance
      distance = workout.sport.pace_basis_metres || 1_000
      distance *= 5 while workout.distance.to_f / distance > MAX_SPLITS
      distance
    end

    def best_efforts
      efforts = workout.best_efforts.includes(:sport).order(:distance_meters).to_a
      places = BestEfforts::PersonalPlaces.new(user:, best_efforts: efforts).call
      efforts.map { Api::Rest::V1::LapSerializers.best_effort(it, places[it.id]) }
    end

    # The workout's power-duration curve (docs/dev/POWER.md §9), with its
    # personal place, in the frozen duration order.
    def power_efforts
      efforts = workout.power_efforts.includes(:sport).order(:duration_seconds).to_a
      places = PowerEfforts::PersonalPlaces.new(user:, efforts:).call
      efforts.map { Api::Rest::V1::LapSerializers.power_effort(it, places[it.id]) }
    end

    def segment_efforts
      efforts = workout.segment_efforts.on_listed_courses.includes(:segment, :sport).order(:started_at, :segment_id, :occurrence_index).to_a
      return [] if efforts.empty?

      places = Segments::PersonalPlaces.new(user:, efforts:).call
      standings = Segments::Standings.new(segments: efforts.map(&:segment).uniq, viewer: user).call
                                         .index_by { [ it.segment.id, it.sport.id ] }
      history = own_history(efforts)
      efforts.map do |effort|
        row = Api::Rest::V1::LapSerializers.segment_effort(effort, places[effort.id], standings[[ effort.segment_id, effort.sport_id ]])
                .except(:id)
                .merge(own_history: history_for(effort, history[[ effort.segment_id, effort.sport_id ]]))
        without_game_figures(row)
      end
    end

    # Every own effort on the same (segment, sport), oldest first. A marked
    # recording's time was computed by the game, so it is not an athlete's
    # comparison.
    def own_history(efforts)
      user.segment_efforts
          .joins(:workout)
          .where(segment_id: efforts.map(&:segment_id).uniq, sport_id: efforts.map(&:sport_id).uniq)
          .where(workouts: { game_distance: false })
          .order(:started_at, :id)
          .pluck(:segment_id, :sport_id, :id, :elapsed_time, :started_at)
          .group_by { [ it[0], it[1] ] }
    end

    def history_for(effort, rows)
      rows = Array(rows)
      times = rows.map { it[3] }.sort
      previous = rows.select { it[4] < effort.started_at }.last
      {
        attempts: rows.size,
        best_time: times.first,
        median_time: times.empty? ? nil : times[times.size / 2],
        rank_among_own: (times.index { it >= effort.elapsed_time } || times.size) + 1,
        previous_attempt: previous && { elapsed_time: previous[3], started_at: time(previous[4]) }
      }
    end

    # The four weeks before this workout: totals for its sport and for every
    # sport, and the last few workouts of the same sport.
    def training
      window = (workout.started_at - TRAINING_WINDOW)...workout.started_at
      before = user.workouts.where(started_at: window)
      same_sport = before.where(sport_id: workout.sport_id)
      {
        window_days: TRAINING_WINDOW.in_days.to_i,
        same_sport: totals(same_sport),
        all_sports: totals(before),
        recent_same_sport: user.workouts.where(sport_id: workout.sport_id).where(started_at: ...workout.started_at)
                               .includes(:sport).newest_first.limit(RECENT_SAME_SPORT).map { summary(it) }
      }
    end

    # A year of the same sport, for the assistant's comparisons and its places
    # (AI.md §3.1, §3.3). Manual entries carry no track and stay out: comparing
    # a recorded ride with a typed one is not a comparison of outings. Marked
    # recordings stay out too, because the game computed their figures.
    def history
      since = workout.started_at - HISTORY_WINDOW
      before = user.workouts.where(started_at: since...workout.started_at)
      same = before.where(sport_id: workout.sport_id).where.not(origin: "manual").where(game_distance: false)
      {
        window_days: HISTORY_WINDOW.in_days.to_i,
        same_sport: same.order(:started_at)
                        .pluck(:started_at, :distance, :moving_time, :ascent, :average_speed,
                               :average_heart_rate, :places)
                        .map { |row| history_row(row) },
        older_same_sport: user.workouts.where(sport_id: workout.sport_id).where(started_at: ...since).exists?,
        # The gap reads every origin, a typed session included: a manual entry
        # five days ago is still a workout of the sport.
        last_same_sport_at: time(user.workouts.where(sport_id: workout.sport_id)
                                     .where(started_at: ...workout.started_at).maximum(:started_at)),
        previous_workouts: user.workouts.where(started_at: ...workout.started_at).count,
        # How much of a habit the sport is, so the model can weigh a record
        # against three lifetime outings without a threshold of our own.
        sport_workouts: user.workouts.where(sport_id: workout.sport_id)
                             .where(started_at: ...workout.started_at).count,
        year_to_date: totals(year_to_date_scope),
        # The whole recorded route in order, with the nature of each place:
        # a hut, a pass or a summit tells a story a bare name does not.
        route_places: route_places,
        places: place_history
      }
    end

    # The confirmed people on the outing (AI.md §3.1), owner-only and never
    # part of the MCP payload. A pending invitation, a refusal or a withdrawal
    # is not company; only a mutual confirmation names someone.
    def companions
      entries = companion_entries
      return { people: [] } if entries.empty?

      history = companion_history(entries)
      { people: entries.map { |entry| entry.merge(history.fetch(entry[:actor_id], {})) } }
    end

    def companion_entries
      people = workout.workout_participations.confirmed.includes(participant_actor: :user)
                      .order(:participant_confirmed_at, :id).filter_map do |participation|
        companion_entry(participation.participant_actor)
      end
      # Where this workout is the participant's own recording, the owner of
      # the source workout is a companion too (SHARED-ACTIVITIES.md).
      people.concat(
        workout.participant_links.confirmed.includes(workout: :user).order(:owner_confirmed_at, :id)
              .filter_map { |participation| companion_entry(participation.workout.user&.actor) }
      )
      people.compact.uniq { it[:actor_id] }.first(COMPANION_LIMIT)
    end

    def companion_entry(actor)
      return if actor.nil? || actor.tombstoned?

      account = actor.user
      name = companion_name(account&.display_name.presence || actor.display_name.presence ||
                            actor.handle.presence || actor.acct)
      return if name.blank?

      { actor_id: actor.id, user_id: account&.id, name: }
    end

    def companion_name(name)
      name.to_s.gsub(/[[:cntrl:]]/, " ").delete("|").squish.truncate(COMPANION_NAME_LIMIT).presence
    end

    # How many outings the owner and each companion already shared, in both
    # directions: the companion on the owner's workout, and the owner on the
    # companion's. One bounded pair of queries, never one per person.
    def companion_history(entries)
      actor_ids = entries.filter_map { it[:actor_id] }
      return {} if actor_ids.empty?

      shared = Hash.new { |hash, key| hash[key] = { workouts: Set.new, this_year: Set.new } }
      forward_rows(actor_ids).each do |actor_id, workout_id, started_at|
        record_together(shared[actor_id], workout_id, started_at)
      end
      reverse_rows(entries).each do |user_id, workout_id, started_at|
        entry = entries.find { it[:user_id] == user_id }
        record_together(shared[entry[:actor_id]], workout_id, started_at) if entry
      end
      shared.transform_values do |row|
        { previous_together: row[:workouts].size, previous_this_year: row[:this_year].size }
      end
    end

    def forward_rows(actor_ids)
      WorkoutParticipation.confirmed.joins(:workout)
                           .where(participant_actor_id: actor_ids, workouts: { user_id: user.id })
                           .where("workouts.started_at < ?", workout.started_at)
                           .pluck(:participant_actor_id, "workouts.id", "workouts.started_at")
    end

    def reverse_rows(entries)
      owner_actor = user.actor
      user_ids = entries.filter_map { it[:user_id] }
      return [] unless owner_actor && user_ids.any?

      WorkoutParticipation.confirmed.joins(:workout)
                           .where(participant_actor_id: owner_actor.id, workouts: { user_id: user_ids })
                           .where("workouts.started_at < ?", workout.started_at)
                           .pluck("workouts.user_id", "workouts.id", "workouts.started_at")
    end

    def record_together(row, workout_id, started_at)
      row[:workouts] << workout_id
      row[:this_year] << workout_id if started_at >= local_year_start
    end

    def history_row(row)
      {
        local_start: local_time(row[0]),
        started_at: time(row[0]),
        distance: number(row[1]),
        moving_time: row[2].to_i,
        ascent: number(row[3]),
        average_speed: number(row[4]),
        average_heart_rate: row[5],
        places: place_names(row[6])
      }
    end

    # Every recorded place in route order, with its nature. The displayed
    # `workouts.places` list is capped at three and loses the kind; the
    # recorded rows keep both (WORKOUT.md, AI.md §3.3).
    def route_places
      @route_places ||= begin
        rows = workout.place_names.order(:position).pluck(:name, :kind)
        rows = place_names(workout.places).map { |name| [ name, nil ] } if rows.empty?
        rows.filter_map do |name, kind|
          value = name.to_s.strip
          next if value.empty?

          { name: value, kind: kind.to_s.presence }
        end
      end
    end

    # What the assistant knows about each displayed place (AI.md §3.3):
    # whether it was visited before, and how often this year. The displayed
    # list is what past workouts stored, so a route marker outside it never
    # claims a first visit it cannot prove.
    def place_history
      names = place_names(workout.places)
      return {} if names.empty?

      names.to_h do |name|
        [ name, { seen_before: seen_before?(name), year_count: year_count_for(name) } ]
      end
    end

    def seen_before?(name)
      workout_places_before.where("workouts.places @> ?", [ { name: } ].to_json).exists?
    end

    def year_count_for(name)
      year_places_scope.where("workouts.places @> ?", [ { name: } ].to_json).count
    end

    # A place is about the year, not the sport: « 9e activité par Chevreuse »
    # counts every outing that started or passed there.
    def year_places_scope
      @year_places_scope ||= user.workouts.where(started_at: local_year_start...workout.started_at)
    end

    def workout_places_before
      @workout_places_before ||= user.workouts.where(started_at: ...workout.started_at)
    end

    def year_to_date_scope
      @year_to_date_scope ||= user.workouts.where(sport_id: workout.sport_id, started_at: local_year_start...workout.started_at)
    end

    def local_year_start
      zone = Time.find_zone(user.time_zone) || Time.zone
      workout.started_at.in_time_zone(zone).beginning_of_year
    end

    def place_names(places)
      Array(places).filter_map { it["name"] if it.is_a?(Hash) }
    end

    def totals(scope)
      count, distance_workouts, distance, moving, elapsed, ascent = scope.pick(
        Arel.sql("COUNT(*)"),
        Arel::Nodes::NamedFunction.new("COUNT", [ Workout.counted_metric_node(:distance, user) ]),
        Workout.counted_sum_node(:distance, user),
        Arel.sql("COALESCE(SUM(moving_time), 0)"),
        Arel.sql("COALESCE(SUM(duration), 0)"),
        Workout.counted_sum_node(:ascent, user)
      )
      { workouts: count, distance_workouts:, distance: number(distance), moving_time: moving.to_i,
        elapsed_time: elapsed.to_i, ascent: number(ascent) }
    end

    # The class methods shared with the other tools, with this workout's owner.
    def local_time(value) = self.class.local_time(user, value)
    def pace(speed, sport) = self.class.pace(speed, sport)
    def number(value) = self.class.number(value)
    def time(value) = self.class.time(value)
    def summary(other) = self.class.summary(other, user)
  end
end
