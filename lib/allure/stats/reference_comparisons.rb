# frozen_string_literal: true

require "digest"

module Allure
  module Stats
    # Stable, text-free reference scales for the year review. Distances and
    # elevations are metres; ratios are dimensionless. Among the references a
    # total covers a handful of times, the seed (the account and the year)
    # picks one. The figures and their sources are in docs/dev/YEAR-REVIEW.md.
    module ReferenceComparisons
      # +kind+ names the sentence family the presentation uses for it.
      Reference = Data.define(:key, :meters, :kind)
      Comparison = Data.define(:key, :ratio, :reference_meters)

      PLEASANT_RATIOS = (1.0..12.0)

      catalogue = lambda do |rows|
        rows.map { |key, meters, kind| Reference.new(key:, meters: meters.to_f, kind:) }.freeze
      end

      # Both catalogues are ordered by size, and no reference is more than
      # twelve times the one before it, so no total falls in a gap.
      DISTANCES = catalogue.call([
        [ :oresund_bridge, 7_845, :length ],
        [ :mont_blanc_tunnel, 11_611, :length ],
        [ :confederation_bridge, 12_900, :length ],
        [ :marathon, 42_195, :marathon ],
        [ :channel_tunnel, 50_450, :length ],
        [ :seikan_tunnel, 53_850, :length ],
        [ :gotthard_base_tunnel, 57_100, :length ],
        [ :suez_canal, 193_300, :length ],
        [ :london_paris, 344_000, :journey ],
        [ :rio_sao_paulo, 361_000, :journey ],
        [ :tokyo_osaka, 396_000, :journey ],
        [ :nairobi_mombasa, 440_000, :journey ],
        [ :grand_canyon, 446_000, :length ],
        [ :london_edinburgh, 534_000, :journey ],
        [ :sydney_melbourne, 713_000, :journey ],
        [ :paris_berlin, 877_000, :journey ],
        [ :santiago_buenos_aires, 1_139_000, :journey ],
        [ :delhi_mumbai, 1_148_000, :journey ],
        [ :rhine, 1_233_000, :river ],
        [ :great_barrier_reef, 2_300_000, :length ],
        [ :murray, 2_508_000, :river ],
        [ :danube, 2_850_000, :river ],
        [ :new_york_los_angeles, 3_936_000, :journey ],
        [ :london_new_york, 5_570_000, :journey ],
        [ :yangtze, 6_300_000, :river ],
        [ :cairo_cape_town, 7_239_000, :journey ],
        [ :trans_siberian_railway, 9_289_000, :length ],
        [ :moon_equator, 10_921_000, :lap ],
        [ :earth_diameter, 12_756_000, :through ],
        [ :london_sydney, 16_994_000, :journey ],
        [ :earth_equatorial_circumference, 40_075_017, :lap ],
        [ :earth_moon, 384_400_000, :moon ]
      ])

      ELEVATIONS = catalogue.call([
        [ :arc_de_triomphe, 49.5, :structure ],
        [ :statue_of_liberty, 93, :structure ],
        [ :big_ben, 96, :structure ],
        [ :great_pyramid, 138.5, :structure ],
        [ :washington_monument, 169, :structure ],
        [ :eiffel_tower, 330, :structure ],
        [ :empire_state_building, 381, :structure ],
        [ :tokyo_skytree, 634, :structure ],
        [ :burj_khalifa, 828, :structure ],
        [ :angel_falls, 979, :structure ],
        [ :ben_nevis, 1_345, :summit ],
        [ :kosciuszko, 2_228, :summit ],
        [ :zugspitze, 2_962, :summit ],
        [ :teide, 3_715, :summit ],
        [ :fuji, 3_776, :summit ],
        [ :matterhorn, 4_478, :summit ],
        [ :kilimanjaro, 5_895, :summit ],
        [ :denali, 6_190, :summit ],
        [ :aconcagua, 6_961, :summit ],
        [ :everest, 8_849, :summit ],
        [ :stratos_jump, 38_969, :sky ],
        [ :karman_line, 100_000, :sky ]
      ])

      KINDS = (DISTANCES + ELEVATIONS).to_h { |reference| [ reference.key, reference.kind ] }.freeze

      module_function

      def distance(distance_meters, seed:)
        compare(DISTANCES, validated(distance_meters, "distance"), seed)
      end

      def elevation(ascent_meters, seed:)
        compare(ELEVATIONS, validated(ascent_meters, "ascent"), seed)
      end

      def kind(key) = KINDS.fetch(key)

      def compare(catalogue, value, seed)
        reference = pick(catalogue, value, seed)
        Comparison.new(key: reference.key, ratio: value / reference.meters,
                       reference_meters: reference.meters).freeze
      end

      # Rendezvous hashing: every candidate draws a score from the seed and its
      # own key, and the highest wins. A growing total therefore keeps its
      # reference until that one leaves the window or a newcomer outscores it.
      # Below the smallest reference the smallest serves as a share; far above
      # the largest, the largest serves.
      def pick(catalogue, value, seed)
        candidates = catalogue.select { |reference| PLEASANT_RATIOS.cover?(value / reference.meters) }
        return candidates.max_by { |reference| Digest::SHA256.digest("#{seed}:#{reference.key}") } if candidates.any?

        catalogue.reverse_each.find { |reference| value >= reference.meters } || catalogue.first
      end

      def validated(value, name)
        number = Float(value)
        raise ArgumentError, "#{name} must be finite and non-negative" unless number.finite? && !number.negative?

        number
      end
      private_class_method :compare, :pick, :validated
    end
  end
end
