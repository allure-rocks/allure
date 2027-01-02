# frozen_string_literal: true

module Stats
  # Owner-scoped, read-only: collects one year of an account as the plain values
  # `Allure::Insights::YearFacts` reads, and returns its facts. The number of
  # queries does not depend on the number of workouts.
  #
  # Dates and year boundaries use the account's time zone, and the distance and
  # ascent are the ones the account's totals count, as in the year review. No
  # coordinate, title, note, description or address is ever selected.
  class YearFacts
    Result = Data.define(:input, :facts, :locale, :unit_system)

    COMPANION_NAME_LIMIT = 40
    COLUMNS = %i[id started_at sport_id distance ascent moving_time average_heart_rate origin game_distance
                 records_excluded contested_metrics].freeze

    def initialize(user:, year:, today:, locale: nil)
      @user = user
      @year = Integer(year)
      @today = today.to_date
      @zone = Time.find_zone!(user.time_zone)
      @locale = (locale || user.locale).to_sym
      raise ArgumentError, "year is in the future" if @year > @today.year
    end

    def call
      input = collect
      facts = Allure::Insights::YearFacts.build(input, locale:, unit_system: user.unit_system)
      Result.new(input:, facts:, locale:, unit_system: user.unit_system)
    end

    private

    attr_reader :user, :year, :today, :zone, :locale

    def values = Allure::Insights::YearFacts

    def range
      @range ||= Date.new(year, 1, 1)..(year == today.year ? today : Date.new(year, 12, 31))
    end

    def collect
      current, history = rows.partition { range.cover?(it.date) }
      ids = current.map(&:id)
      places = place_names(ids)
      values::Year.new(
        year:, range:, week_start: user.week_start, sports: sports_by_slug,
        activities: current.map { it.with(places: places.fetch(it.id, [])) }, history:,
        segment_passes: segment_passes(ids),
        companions: companions(ids)
      )
    end

    def sports
      @sports ||= ::Sport.all.index_by(&:id)
    end

    def sports_by_slug
      sports.values.to_h do |sport|
        [ sport.slug, values::Sport.new(slug: sport.slug, pace: sport.pace_speed_display != "speed",
                                        basis: sport.pace_basis_metres || 1_000, virtual: sport.virtual) ]
      end
    end

    # Every workout up to the end of the covered range: the year, and the past
    # that says what is new in it.
    def rows
      finish = zone.local(range.end.year, range.end.month, range.end.day).tomorrow
      user.workouts.where("workouts.started_at < ?", finish).order(:started_at, :id).pluck(*COLUMNS).map do |row|
        id, started_at, sport_id, distance, ascent, moving_time, heart_rate, origin, game, excluded, contested = row
        counted = !game || user.count_game_distance?
        values::Activity.new(
          id:, date: started_at.in_time_zone(zone).to_date, sport: sports.fetch(sport_id).slug,
          distance: counted ? distance.to_f : 0.0, ascent: counted ? ascent.to_f : 0.0,
          moving_time: moving_time.to_i, heart_rate:, origin:,
          trusted: !excluded && Array(contested).empty?, places: []
        )
      end
    end

    # The year's places only: what a member returned to.
    def place_names(ids)
      WorkoutPlaceName.where(user:, workout_id: ids).order(:workout_id, :position)
                      .pluck(:workout_id, :name, :kind)
                      .group_by(&:first)
                      .transform_values { |names| names.map { |_, name, kind| values::Place.new(name:, kind:) } }
    end

    def segment_passes(ids)
      user.segment_efforts.on_listed_courses
          .where(workout_id: ids, segment_id: ::Segment.visible_to(user).select(:id))
          .joins(:segment, :workout)
          .pluck(:segment_id, "segments.name", :sport_id, :workout_id, :started_at, :elapsed_time,
                 "workouts.game_distance")
          .map do |segment_id, name, sport_id, workout_id, started_at, elapsed_time, game_distance|
        values::SegmentPass.new(segment_id:, name:, sport: sports.fetch(sport_id).slug, workout_id:, started_at:,
                                elapsed_time: game_distance ? nil : elapsed_time)
      end
    end

    # Mutual confirmations only, seen from each side: a participant on the
    # member's recording, the owner of the recording a member's own one is
    # linked to, and the owner of the source of a member's credit.
    def companions(ids)
      pairs = WorkoutParticipation.confirmed.where(workout_id: ids).pluck(:workout_id, :participant_actor_id)
      pairs += WorkoutParticipation.confirmed.where(participant_workout_id: ids).joins(workout: { user: :actor })
                                   .pluck(:participant_workout_id, "actors.id")
      pairs += credit_pairs(ids)
      return [] if pairs.empty?

      actors = Actor.where(id: pairs.map(&:last).uniq).includes(:user).index_by(&:id)
      pairs.uniq.filter_map do |workout_id, actor_id|
        actor = actors[actor_id]
        next if actor.nil? || actor.tombstoned? || actor.user_id == user.id

        name = companion_name(actor)
        values::Companion.new(workout_id:, person: actor_id, name:) if name
      end
    end

    def credit_pairs(ids)
      actor = user.actor
      return [] unless actor

      credits = user.workouts.credit_rows_only.where(id: ids).where.not(credited_from_workout_id: nil)
                    .pluck(:credited_from_workout_id, :id).to_h
      return [] if credits.empty?

      WorkoutParticipation.confirmed.credits.where(participant_actor: actor, workout_id: credits.keys)
                          .joins(workout: { user: :actor })
                          .pluck(:workout_id, "actors.id")
                          .map { |source_id, actor_id| [ credits.fetch(source_id), actor_id ] }
    end

    def companion_name(actor)
      name = actor.user&.display_name.presence || actor.display_name.presence || actor.handle.presence || actor.acct
      name.to_s.gsub(/[[:cntrl:]]/, " ").delete("|").squish.truncate(COMPANION_NAME_LIMIT).presence
    end
  end
end
