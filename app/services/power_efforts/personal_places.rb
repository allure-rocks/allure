# frozen_string_literal: true

module PowerEfforts
  # The owner's personal place of each given power effort among all their own
  # efforts over the same (sport, duration): 1 is the record, 2 and 3 the
  # second and third best power (docs/dev/POWER.md §7.5). Derived on read,
  # never stored, never published. The order mirrors
  # `Records::RecomputeService`: average power descending, then the earlier
  # start, then the earlier row.
  class PersonalPlaces
    LIMIT = 3

    def initialize(user:, efforts:)
      @user = user
      @efforts = Array(efforts)
    end

    # { power_effort_id => place } for the efforts placed in the top three.
    def call
      return {} if @user.nil? || @efforts.empty?

      ranked = @user.power_efforts
        .where(sport_id: @efforts.map(&:sport_id).uniq, duration_key: @efforts.map(&:duration_key).uniq)
        .where(workout_id: Workout.records_eligible.select(:id))
        .select(:id, Arel.sql(<<~SQL.squish))
          ROW_NUMBER() OVER (PARTITION BY sport_id, duration_key
                             ORDER BY average_power DESC, started_at ASC, id ASC) AS place
        SQL

      PowerEffort.from(ranked, :power_efforts)
        .where(id: @efforts.map(&:id))
        .where("place <= ?", LIMIT)
        .pluck(:id, :place)
        .to_h
    end
  end
end
