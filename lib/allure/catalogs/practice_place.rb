# frozen_string_literal: true

module Allure
  module Catalogs
    # Where a recording happened (docs/dev/CATALOGS.md §3): the real world, or
    # one virtual platform. A catalog course is only matched against the
    # activities of its own practice place. The value is derived, never stored:
    # a non-virtual sport is the real world, a virtual sport is the platform
    # its source names, and a virtual recording of an unknown platform has no
    # practice place at all.
    module PracticePlace
      REAL = "real"

      module_function

      def for(virtual:, source:)
        return REAL unless virtual

        Allure::Virtual::Platforms.for_creator(source)&.key
      end
    end
  end
end
