# frozen_string_literal: true

module Stats
  # Which years a member can open a review of, for the ways in: one query on
  # the member's own workouts, on their own calendar, up to today.
  class YearReviewYears
    def initialize(user:, today:)
      @user = user
      @today = today.to_date
      @zone = Time.find_zone!(user.time_zone)
    end

    # Every year with an activity, newest first.
    def call
      # `started_at` is naive UTC: read it as UTC, then on the member's clock.
      as_utc = Arel::Nodes::InfixOperation.new("AT TIME ZONE", Workout.arel_table[:started_at],
        Arel::Nodes.build_quoted("UTC"))
      local = Arel::Nodes::InfixOperation.new("AT TIME ZONE", as_utc, Arel::Nodes.build_quoted(@user.time_zone))
      year = Arel::Nodes::NamedFunction.new("date_part", [ Arel::Nodes.build_quoted("year"), local ])

      @user.workouts.where(started_at: ...midnight(@today + 1)).distinct.pluck(year).map(&:to_i).sort.reverse
    end

    # The year the hub invites the member to look back on: December's own year
    # and, in January, the one just ended. Nil the rest of the time, without a
    # query, and nil for a year without activities.
    def promoted
      year = { 12 => @today.year, 1 => @today.year - 1 }[@today.month]
      return unless year

      from = midnight(Date.new(year, 1, 1))
      upto = midnight([ Date.new(year + 1, 1, 1), @today + 1 ].min)
      year if @user.workouts.exists?(started_at: from...upto)
    end

    private

    def midnight(date) = @zone.local(date.year, date.month, date.day)
  end
end
