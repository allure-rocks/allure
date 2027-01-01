# frozen_string_literal: true

module Allure
  module Stats
    # Ranks the places of a year from its workouts' recorded place names, for
    # the words behind the story's opening screen. Pure: it takes
    # [workout_id, name, kind] rows. The rule is in docs/dev/YEAR-REVIEW.md.
    module YearPlaces
      Place = Data.define(:name, :workouts, :weight)
      Candidate = Data.define(:key, :name, :workouts, :score)

      LIMIT = 24
      # Places worth remembering from a single visit.
      REMARKABLE_KINDS = %w[summit pass hut viewpoint waterfall spring cave landmark].freeze
      # A game's world is not somewhere the member went, and a road is not a place.
      SKIPPED_KINDS = %w[virtual_venue route].freeze
      # « D 982 », « N7 », « A-3 »: a road number that reached a name.
      ROAD_REFERENCE = /\A\p{L}{1,3}[\s-]?\d+\p{L}?\z/
      BOOST = 2.0

      module_function

      # +memorable_ids+ are the workouts whose places are boosted.
      def call(rows, memorable_ids:)
        usable = rows.select { |_id, name, kind| usable?(name, kind) }
        ranked = usable.group_by { |_id, name, _kind| key(name) }
          .map { |key, entries| candidate(key, entries, memorable_ids) }
          .sort_by { |place| [ -place.score, -place.workouts, place.key ] }
          .first(LIMIT)

        ranked.map do |place|
          Place.new(name: place.name, workouts: place.workouts, weight: place.score / ranked.first.score).freeze
        end.freeze
      end

      # The square root keeps the home town first without letting it and its
      # neighbours crowd out a summit reached once.
      def candidate(key, entries, memorable_ids)
        ids = entries.map(&:first).uniq
        score = Math.sqrt(ids.size)
        score += BOOST if entries.any? { |_id, _name, kind| REMARKABLE_KINDS.include?(kind) }
        score += BOOST if ids.intersect?(memorable_ids)

        Candidate.new(key:, name: spelling(entries), workouts: ids.size, score:)
      end

      # The most frequent stored spelling; on a tie the accented one, which
      # sorts after its bare form.
      def spelling(entries)
        entries.map { |_id, name, _kind| name.strip }.tally.max_by { |name, count| [ count, name ] }.first
      end

      def usable?(name, kind)
        text = name.to_s.strip
        !SKIPPED_KINDS.include?(kind) && text.scan(/\p{L}/).size >= 2 && !text.match?(ROAD_REFERENCE)
      end

      # Case and Latin accents aside. Only the combining accents are removed, so
      # names in other scripts stay distinct.
      def key(name)
        name.unicode_normalize(:nfkd).gsub(/[\u0300-\u036f]/, "").downcase(:fold).split.join(" ")
      end
      private_class_method :candidate, :spelling, :usable?, :key
    end
  end
end
