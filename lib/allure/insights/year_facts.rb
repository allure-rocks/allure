# frozen_string_literal: true

module Allure
  module Insights
    # A year turned into verified facts, each one a sentence a member reads
    # (`insights.year.facts.*`). Pure: it reads the plain values
    # `Stats::YearFacts` collects and touches neither the database nor the
    # network. Each detector returns zero or more facts and stays silent when
    # the data is thin; none reads a coordinate, a note, a description or an
    # address, says anything about health, or reports a decline. None repeats a
    # figure its screen of the year review already shows
    # (docs/dev/YEAR-REVIEW.md §5).
    class YearFacts
      # --- the input ----------------------------------------------------------

      # `date` and `hour` are the owner's local ones; `distance` and `ascent`
      # are the counted SI figures; `trusted` is false for a workout its owner
      # excluded from records or whose readings are contested.
      # The heart rate only keeps a harder effort from passing as a
      # progression; it is never written in a fact. A segment pass has no
      # `elapsed_time` when a game computed its time; it still counts as a
      # return, but is not a timed comparison.
      Activity = Data.define(
        :id, :date, :sport, :distance, :ascent, :moving_time, :heart_rate, :origin, :trusted, :places
      )
      Sport = Data.define(:slug, :pace, :basis, :virtual)
      Place = Data.define(:name, :kind)
      SegmentPass = Data.define(:segment_id, :name, :sport, :workout_id, :started_at, :elapsed_time)
      # Only ever built from a mutually confirmed participation.
      Companion = Data.define(:workout_id, :person, :name)
      Year = Data.define(:year, :range, :week_start, :sports, :activities, :history, :segment_passes, :companions)

      # --- the thresholds -----------------------------------------------------

      # "First time" means something only when the account had a real past.
      HISTORY_ACTIVITIES = 10
      HISTORY_DAYS = 180
      # A comeback: a long pause in an established habit, and a real return.
      BREAK_DAYS = 42
      BREAK_HABIT = 5
      BREAK_HABIT_DAYS = 180
      BREAK_RETURN = 5
      STREAK_DAYS = 5
      # Progression: the first against the last third of the comparable
      # outings of one sport.
      PROGRESSION_GROUP = 5
      PROGRESSION_SPAN_DAYS = 120
      PROGRESSION_GAIN = 0.05
      PROGRESSION_GAIN_WITH_HEART_RATE = 0.04
      PROGRESSION_HEART_RATE_MARGIN = 3
      PROGRESSION_HEART_RATE_COVERAGE = 2.0 / 3
      COMPARABLE_DISTANCE = 0.25
      # Metres of ascent per kilometre.
      COMPARABLE_CLIMBING = 8.0
      MILESTONE_HISTORY = 5
      MILESTONES = {
        "running" => [ 10_000, 21_097.5, 42_195 ],
        "cycling" => [ 50_000, 100_000, 200_000 ],
        "walking" => [ 20_000, 30_000 ]
      }.freeze
      ASCENT_MILESTONES = [ 1_000, 2_000, 3_000 ].freeze
      FIRST_SPORTS = 2
      PLACE_RETURNS = 3
      SEGMENT_RETURNS = 5
      SEGMENT_GAIN_PASSES = 3
      SEGMENT_GAIN = 0.03
      SEGMENT_GAIN_SECONDS = 5
      COMPANION_ACTIVITIES = 3
      MONTH_ACTIVITIES = 20
      MONTH_DISTANCE = 100_000
      # How far the longest month in distance must lead the month the months
      # screen already names (its moving-time peak).
      MONTH_LEAD = 1.1
      FULL_YEAR_DAYS = 300
      TAKEOVER_ACTIVITIES = 8
      TAKEOVER_LEAD = 0.50
      TAKEOVER_BEFORE = 0.25
      PEAK_DAYS = 20
      PEAK_DAY_SECONDS = 3 * 3_600
      PEAK_DAY_RATIO = 3.0
      PEAK_WEEKS = 10
      PEAK_WEEK_DISTANCE = 50_000
      PEAK_WEEK_RATIO = 2.5
      SPORTS_IN_A_DAY = 3
      # One outing's share of the year: a small year only when one outing
      # dominates it.
      PROPORTION_ACTIVITIES = 5
      PROPORTION_BUSY_ACTIVITIES = 10
      PROPORTION_SHARE = 0.40
      PROPORTION_BUSY_SHARE = 0.15
      PROPORTION_DISTANCE = 100_000
      PROPORTION_ASCENT = 1_000
      SHIFT_ACTIVITIES = 10
      SHIFT_MONTHS = 6
      SHIFT_DAYS_GAIN = 0.20
      SHIFT_SPORT_SHARE = 0.35

      class << self
        def build(input, locale:, unit_system:)
          new(input, locale:, unit_system:).build
        end

        # A day as the year review writes it: « 1er mars » in French.
        def day_text(value, format:, locale:)
          text = I18n.l(value, format:, locale:)
          locale.to_sym == :fr && value.day == 1 ? text.sub(/\A1 /, "1er ") : text
        end
      end

      def initialize(input, locale:, unit_system:)
        @input = input
        @locale = locale.to_sym
        @format = Format.new(locale: @locale, unit_system:)
      end

      def build
        return [] if activities.empty?

        [
          comeback_facts, streak_facts, progression_facts, milestone_facts, first_sport_facts, return_facts,
          company_facts, month_facts, takeover_facts, peak_facts, proportion_facts, shift_facts
        ].flatten.compact
      end

      private

      attr_reader :input, :locale, :format

      # --- shared -------------------------------------------------------------

      def fact(id, key, variables, weight:, value: nil, workout_ids: [])
        YearFact.new(id:, kind: id.split(":").first,
                     display: I18n.t("insights.year.facts.#{key}", locale:, **variables),
                     value:, workout_ids:, weight:)
      end

      # Oldest first; outings of one day keep the order they were given in.
      def activities
        @activities ||= input.activities.each_with_index.sort_by { |activity, index| [ activity.date, index ] }
                             .map(&:first)
      end

      def history = input.history

      def sport(slug) = input.sports.fetch(slug)
      def virtual?(activity) = sport(activity.sport).virtual
      def family(slug) = Allure::Together::SportFamilies.family(slug)
      def sport_name(slug) = I18n.t("sports.#{slug}", locale:, default: slug.to_s.humanize)

      # The name of a family is the name of its most practised sport: a road
      # cyclist reads « Cyclisme sur route », not a family nobody sees.
      def family_name(name)
        slugs = (activities + history).map(&:sport).select { family(it) == name }
        sport_name(slugs.tally.max_by { |slug, count| [ count, slug ] }.first)
      end

      def complete_year? = input.range.end == Date.new(input.year, 12, 31)

      def established_history?
        return @established_history if defined?(@established_history)

        @established_history = history.size >= HISTORY_ACTIVITIES &&
          (input.range.begin - history.map(&:date).min).to_i >= HISTORY_DAYS
      end

      def date(value) = self.class.day_text(value, format: :day_month, locale:)

      def month(number) = I18n.t("date.month_names", locale:).fetch(number)
      def month_span(first, last) = first == last ? month(first) : "#{month(first)}–#{month(last)}"

      def distance(metres) = format.distance(metres, precision: metres >= 100_000 ? 0 : 1)

      # Whole hours from ten hours up: nobody reads the minutes of a year.
      def duration(seconds)
        format.duration_human(seconds >= 36_000 ? (seconds / 3_600.0).round * 3_600 : (seconds / 60) * 60)
      end

      def number(value) = format.decimal(value.round(1), precision: 1)

      def median(values)
        return if values.empty?

        sorted = values.sort
        middle = sorted.size / 2
        sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
      end

      def share(part, whole) = whole.positive? ? part.to_f / whole : 0.0

      def by_date = @by_date ||= activities.group_by(&:date)

      def by_week
        @by_week ||= activities.group_by { Allure::Stats::Trends.week_start_on_or_before(it.date, input.week_start) }
      end

      def family_time(rows)
        rows.group_by { family(it.sport) }.transform_values { |group| group.sum(&:moving_time) }
      end

      def leading_family(rows)
        times = family_time(rows)
        total = times.values.sum
        return if total.zero?

        name, seconds = times.max_by { |key, value| [ value, key ] }
        [ name, share(seconds, total), times ]
      end

      # --- a comeback ---------------------------------------------------------

      def comeback_facts
        dates = (history + activities).map(&:date).uniq.sort
        breaks = dates.each_cons(2).filter_map do |last, back|
          next unless input.range.cover?(back)

          days = (back - last).to_i - 1
          next if days < BREAK_DAYS

          habit = (history + activities).count { it.date <= last && it.date > last - BREAK_HABIT_DAYS }
          returned = activities.count { it.date >= back }
          [ days, back, returned ] if habit >= BREAK_HABIT && returned >= BREAK_RETURN
        end
        days, back, returned = breaks.max_by(&:first)
        return [] unless days

        [ fact("break:comeback", "comeback", { days:, date: date(back), count: returned }, value: days, weight: 90) ]
      end

      # --- streaks ------------------------------------------------------------

      # The longest run of weeks is already on the time screen; days in a row
      # are not.
      def streak_facts
        run = by_date.keys.sort.slice_when { |a, b| (b - a).to_i != 1 }.max_by(&:size).to_a
        return [] if run.size < STREAK_DAYS

        [ fact("streak:days", "streak_days", { count: run.size, from: date(run.first), to: date(run.last) },
               value: run.size, weight: 68) ]
      end

      # --- progression --------------------------------------------------------

      def progression_facts
        best = activities.select { progression_candidate?(it) }.group_by(&:sport)
                         .filter_map { |slug, rows| progression(slug, rows) }
                         .max_by { it[:gain] }
        return [] unless best

        early, late = best.values_at(:early, :late)
        info = sport(best[:sport])
        [ fact("progression:speed", "progression.#{info.pace ? 'pace' : 'speed'}",
               { sport: sport_name(best[:sport]), distance: distance(best[:distance]),
                 before: shown_speed(info, best[:before]), after: shown_speed(info, best[:after]),
                 early: month_span(early.first.date.month, early.last.date.month),
                 late: month_span(late.first.date.month, late.last.date.month) },
               value: best[:gain], weight: 94) ]
      end

      def progression_candidate?(activity)
        activity.trusted && activity.origin == "import" && !virtual?(activity) &&
          activity.distance >= 1_000 && activity.moving_time.positive?
      end

      def progression(slug, rows)
        usual = median(rows.map(&:distance))
        climbing = median(rows.map { climbing_rate(it) })
        rows = rows.select do
          (it.distance - usual).abs <= usual * COMPARABLE_DISTANCE &&
            (climbing_rate(it) - climbing).abs <= COMPARABLE_CLIMBING
        end
        size = rows.size / 3
        return if size < PROGRESSION_GROUP

        early = rows.first(size)
        late = rows.last(size)
        return if (late[size / 2].date - early[size / 2].date).to_i < PROGRESSION_SPAN_DAYS

        before = median(early.map { speed_of(it) })
        after = median(late.map { speed_of(it) })
        heart_rates = [ early, late ].map { |group| group.filter_map(&:heart_rate) }
        with_heart_rate = heart_rates.all? { it.size >= size * PROGRESSION_HEART_RATE_COVERAGE }
        # A faster month bought with a harder effort is not a progression.
        return if with_heart_rate && median(heart_rates.last) > median(heart_rates.first) + PROGRESSION_HEART_RATE_MARGIN

        gain = (after - before) / before
        return if gain < (with_heart_rate ? PROGRESSION_GAIN_WITH_HEART_RATE : PROGRESSION_GAIN)

        { sport: slug, early:, late:, before:, after:, gain:, distance: usual }
      end

      def speed_of(activity) = activity.distance.to_f / activity.moving_time
      def climbing_rate(activity) = activity.ascent / (activity.distance / 1_000.0)

      def shown_speed(info, mps)
        return format.speed(mps) unless info.pace

        format.pace((info.basis / mps).round, basis: info.basis)
      end

      # --- milestones ---------------------------------------------------------

      def milestone_facts
        return [] unless established_history?

        facts = MILESTONES.filter_map { |name, thresholds| distance_milestone(name, thresholds) }
        facts << ascent_milestone
      end

      def distance_milestone(name, thresholds)
        past = history.select { family(it.sport) == name }
        return if past.size < MILESTONE_HISTORY

        record = past.map(&:distance).max
        current = activities.select { family(it.sport) == name && it.trusted && !virtual?(it) }
        threshold = thresholds.reverse.find { |value| record < value && current.any? { it.distance >= value } }
        return unless threshold

        first = current.find { it.distance >= threshold }
        key = case threshold
        when 21_097.5 then "milestone.half_marathon"
        when 42_195 then "milestone.marathon"
        else "milestone.distance"
        end
        fact("milestone:#{name}", key,
             { threshold: format.distance(threshold, precision: 0), distance: format.distance(first.distance, precision: 1),
               date: date(first.date), sport: sport_name(first.sport) },
             value: first.distance, workout_ids: [ first.id ], weight: 96)
      end

      def ascent_milestone
        return if history.size < MILESTONE_HISTORY

        record = history.map(&:ascent).max
        current = activities.select { it.trusted && !virtual?(it) }
        threshold = ASCENT_MILESTONES.reverse.find { |value| record < value && current.any? { it.ascent >= value } }
        return unless threshold

        first = current.find { it.ascent >= threshold }
        fact("milestone:ascent", "milestone.ascent",
             { threshold: format.elevation(threshold), ascent: format.elevation(first.ascent),
               date: date(first.date), sport: sport_name(first.sport) },
             value: first.ascent, workout_ids: [ first.id ], weight: 93)
      end

      # --- a first time -------------------------------------------------------

      def first_sport_facts
        return [] unless established_history?

        known = history.map { family(it.sport) }.uniq
        activities.group_by { family(it.sport) }.except(*known)
                  .sort_by { |name, rows| [ -rows.size, name ] }.first(FIRST_SPORTS)
                  .each_with_index.map do |(_name, rows), index|
          fact("first:sport:#{index + 1}", "first_sport",
               { sport: sport_name(rows.first.sport), date: date(rows.first.date) }, value: rows.size, weight: 82)
        end
      end

      # [activity, place] pairs of the year's real-world places, oldest first.
      def real_places
        activities.reject { virtual?(it) }.flat_map do |activity|
          activity.places.filter_map { |place| [ activity, place ] if real_place?(place) }
        end
      end

      def real_place?(place)
        !Allure::Stats::YearPlaces::SKIPPED_KINDS.include?(place.kind) &&
          place.name.to_s.scan(/\p{L}/).size >= 2 &&
          !place.name.strip.match?(Allure::Stats::YearPlaces::ROAD_REFERENCE)
      end

      def remarkable?(place) = Allure::Stats::YearPlaces::REMARKABLE_KINDS.include?(place.kind)
      def place_key(name) = name.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.squish
      def place_kind(place) = I18n.t("insights.facts.place_kinds.#{place.kind}", locale:)

      # --- what one returns to ------------------------------------------------

      def return_facts = [ segment_return_fact, segment_gain_fact, place_return_fact ].compact

      def segment_return_fact
        passes = input.segment_passes.group_by(&:segment_id)
                      .map { |_id, rows| [ rows.map(&:workout_id).uniq.size, rows.first.name ] }
                      .max_by { |count, name| [ count, name ] }
        return unless passes && passes.first >= SEGMENT_RETURNS

        count, name = passes
        fact("return:segment", "return_segment", { count:, name: }, value: count, weight: 76)
      end

      def segment_gain_fact
        trusted = activities.select(&:trusted).to_set(&:id)
        gains = input.segment_passes.select { trusted.include?(it.workout_id) && it.elapsed_time }
                     .group_by { [ it.segment_id, it.sport ] }.filter_map do |_key, rows|
          rows = rows.sort_by(&:started_at)
          next if rows.map(&:workout_id).uniq.size < SEGMENT_GAIN_PASSES

          first = rows.first.elapsed_time
          best = rows.map(&:elapsed_time).min
          gain = first - best
          next if gain < SEGMENT_GAIN_SECONDS || gain < first * SEGMENT_GAIN

          [ share(gain, first), rows.first.name, best, gain ]
        end
        _, name, best, gain = gains.max_by { |ratio, segment, *| [ ratio, segment ] }
        return unless name

        fact("return:segment_gain", "segment_gain",
             { name:, time: format.duration(best), delta: format.duration_span(gain) }, value: gain, weight: 86)
      end

      # Only natural features and landmarks: the home town is in every outing.
      def place_return_fact
        visits = real_places.select { |_, place| remarkable?(place) }
                            .group_by { |_, place| place_key(place.name) }
                            .map { |_key, rows| [ rows.map { it.first.id }.uniq.size, rows.first.last ] }
        count, place = visits.max_by { |size, candidate| [ size, candidate.name ] }
        return unless count && count >= PLACE_RETURNS

        fact("return:place", "return_place", { count:, place: place.name, kind: place_kind(place) },
             value: count, weight: 74)
      end

      # --- company ------------------------------------------------------------

      def company_facts
        ids = activities.to_set(&:id)
        people = input.companions.select { ids.include?(it.workout_id) }.group_by(&:person)
                      .map { |person, rows| [ rows.map(&:workout_id).uniq.size, rows.first.name, person ] }
        count, name = people.max_by { |size, other, _| [ size, other ] }
        return [] unless count && count >= COMPANION_ACTIVITIES

        [ fact("company:top", "company", { count:, name: }, value: count, weight: 88) ]
      end

      # --- the longest month --------------------------------------------------

      # The months screen draws moving time and names its peak: a month that
      # leads in distance is told only when it is another one.
      def month_facts
        return [] if activities.size < MONTH_ACTIVITIES

        months = activities.group_by { it.date.month }
        time = months.transform_values { |rows| rows.sum(&:moving_time) }
        length = months.transform_values { |rows| rows.sum(&:distance) }
        shown, _ = time.min_by { |number, seconds| [ -seconds, number ] }
        best, metres = length.min_by { |number, value| [ -value, number ] }
        return [] if best == shown || metres < MONTH_DISTANCE || metres < length.fetch(shown) * MONTH_LEAD

        [ fact("month:distance", "month_distance", { month: month(best), distance: distance(metres) },
               value: metres, weight: 56) ]
      end

      # --- a sport taking over ------------------------------------------------

      def takeover_facts
        return [] if input.range.count < FULL_YEAR_DAYS

        early, late = activities.partition { it.date.month <= 6 }
        return [] if early.size < TAKEOVER_ACTIVITIES || late.size < TAKEOVER_ACTIVITIES

        old_leader, old_share, early_times = leading_family(early)
        new_leader, new_share, = leading_family(late)
        return [] unless old_leader && new_leader && old_leader != new_leader

        before = share(early_times.fetch(new_leader, 0), early_times.values.sum)
        return [] if old_share < TAKEOVER_LEAD || new_share < TAKEOVER_LEAD || before > TAKEOVER_BEFORE

        [ fact("takeover:sport", "takeover",
               { sport: family_name(new_leader), previous: family_name(old_leader), share: format.share(new_share),
                 before: format.share(before) },
               value: new_share, weight: 85) ]
      end

      # --- unusual days and weeks ---------------------------------------------

      def peak_facts = [ peak_day_fact, peak_week_fact, many_sports_day_fact ].compact

      def peak_day_fact
        return if by_date.size < PEAK_DAYS

        times = by_date.transform_values { |rows| rows.sum(&:moving_time) }
        day, seconds = times.max_by { |key, value| [ value, key ] }
        usual = median(times.values)
        return unless seconds >= PEAK_DAY_SECONDS && usual.positive? && seconds >= usual * PEAK_DAY_RATIO

        fact("peak:day", "peak_day",
             { date: date(day), duration: duration(seconds), ratio: number(seconds / usual.to_f) },
             value: seconds, workout_ids: by_date.fetch(day).map(&:id), weight: 78)
      end

      def peak_week_fact
        return if by_week.size < PEAK_WEEKS

        distances = by_week.transform_values { |rows| rows.sum(&:distance) }
        week, metres = distances.max_by { |key, value| [ value, key ] }
        usual = median(distances.values.select(&:positive?))
        return unless usual && metres >= PEAK_WEEK_DISTANCE && metres >= usual * PEAK_WEEK_RATIO

        fact("peak:week", "peak_week",
             { date: date([ week, input.range.begin ].max), distance: distance(metres),
               ratio: number(metres / usual.to_f) },
             value: metres, weight: 72)
      end

      def many_sports_day_fact
        day, count = by_date.map { |key, rows| [ key, rows.map { family(it.sport) }.uniq.size ] }
                            .max_by { |key, size| [ size, key ] }
        return if count.to_i < SPORTS_IN_A_DAY

        fact("peak:sports", "peak_sports", { date: date(day), count: }, value: count, weight: 77)
      end

      # --- one outing's share of the year -------------------------------------

      def proportion_facts
        found = [ proportion(:ascent, PROPORTION_ASCENT), proportion(:distance, PROPORTION_DISTANCE) ].compact
        # One outing is told once, on the figure it weighs most in.
        found.group_by { it[:activity].id }.values.map { |rows| rows.max_by { it[:share] } }.map do |row|
          metric = row[:metric]
          value = metric == :ascent ? format.elevation(row[:value]) : distance(row[:value])
          fact("proportion:#{metric}", "proportion.#{metric}",
               { date: date(row[:activity].date), share: format.share(row[:share]), value:,
                 sport: sport_name(row[:activity].sport) },
               value: row[:share], workout_ids: [ row[:activity].id ], weight: 80)
        end
      end

      def proportion(metric, floor)
        rows = activities.select { it.public_send(metric).positive? }
        total = rows.sum { it.public_send(metric) }
        return if rows.size < PROPORTION_ACTIVITIES || total < floor

        best = rows.select(&:trusted).max_by { [ it.public_send(metric), it.id ] }
        needed = rows.size >= PROPORTION_BUSY_ACTIVITIES ? PROPORTION_BUSY_SHARE : PROPORTION_SHARE
        return unless best && share(best.public_send(metric), total) >= needed

        { metric:, activity: best, value: best.public_send(metric), share: share(best.public_send(metric), total) }
      end

      # --- against the year before --------------------------------------------

      # Only rises: a smaller year is never told. Distance and ascent against
      # the year before are already on their screens.
      def shift_facts
        previous = previous_activities
        return [] unless comparable_previous?(previous)

        # A mid-year takeover already says which sport leads now.
        [ days_shift_fact(previous), (sport_shift_fact(previous) if takeover_facts.empty?) ].compact
      end

      # The same span one year earlier, up to today's date for a live year.
      def previous_activities
        range = input.range.begin.prev_year..input.range.end.prev_year
        history.select { range.cover?(it.date) }
      end

      # A year imported in part would turn any import into a rise.
      def comparable_previous?(previous)
        covered = input.range.end.month
        previous.size >= SHIFT_ACTIVITIES &&
          previous.map { it.date.month }.uniq.size >= [ SHIFT_MONTHS, (covered / 2.0).ceil ].min
      end

      def days_shift_fact(previous)
        before = previous.map(&:date).uniq.size
        gain = (by_date.size - before).to_f / before
        return if gain < SHIFT_DAYS_GAIN

        fact("shift:days", complete_year? ? "shift_days" : "shift_days_so_far",
             { percent: format.share(gain), current: by_date.size.to_s, previous: before.to_s, year: input.year - 1 },
             value: gain, weight: 69)
      end

      def sport_shift_fact(previous)
        leader, current_share, = leading_family(activities)
        before, before_share, = leading_family(previous)
        return unless leader && before && leader != before
        return if current_share < SHIFT_SPORT_SHARE || before_share < SHIFT_SPORT_SHARE

        fact("shift:sport", "shift_sport",
             { sport: family_name(leader), previous: family_name(before), year: input.year - 1 }, weight: 75)
      end
    end
  end
end
