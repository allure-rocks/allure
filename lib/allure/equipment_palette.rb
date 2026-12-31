# frozen_string_literal: true

module Allure
  # Equipment types use the served Tabler icon font. The mapping is the only
  # place that chooses a glyph; unknown types fall back to a neutral package.
  module EquipmentPalette
    ICONS = {
      "bike" => "bike",
      "bike_trainer" => "bike",
      "board" => "sailboat",
      "kayak_boat" => "kayak",
      "misc" => "package",
      "paddle" => "anchor",
      "racket" => "ball-tennis",
      "skates" => "ice-skating",
      "shoes" => "shoe",
      "skis" => "ski-jumping",
      "snowshoes" => "snowboarding"
    }.freeze
    DEFAULT_ICON = "package"

    module_function

    def icon_for(slug) = ICONS.fetch(slug.to_s, DEFAULT_ICON)
  end
end
