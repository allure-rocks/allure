# frozen_string_literal: true

module Allure
  module Insights
    # Which fact each screen of the year review tells (docs/dev/YEAR-REVIEW.md
    # §5): at most one per screen, never the same twice, and none where nothing
    # is notable. Pure.
    module YearHighlights
      # Story order. A screen takes the heaviest fact of its own kinds; the
      # recap takes the heaviest one left. The opening tells none.
      SCREENS = {
        "distance" => %w[milestone:running milestone:cycling milestone:walking proportion:distance peak:week],
        "elevation" => %w[milestone:ascent proportion:ascent],
        "time" => %w[break: streak: peak:day shift:days peak:sports],
        "sports" => %w[takeover: first:sport shift:sport],
        "months" => %w[month:],
        "outing" => %w[company: return:place],
        "records" => %w[progression: return:segment_gain return:segment],
        "recap" => [ "" ]
      }.freeze

      module_function

      # { screen => fact }, among the screens the story has. +outing_id+ is the
      # outing of the year, whose own figures its screen already shows: a
      # busiest day made of it alone would say them again.
      def call(facts, screens: SCREENS.keys, outing_id: nil)
        available = facts.reject { it.kind == "peak" && outing_id && it.workout_ids == [ outing_id ] }
        SCREENS.slice(*screens).each_with_object({}) do |(screen, prefixes), chosen|
          fact = available.select { |candidate| prefixes.any? { candidate.id.start_with?(it) } }
                          .min_by { [ -it.weight, it.id ] }
          next unless fact

          chosen[screen] = fact
          available -= [ fact ]
        end
      end
    end
  end
end
