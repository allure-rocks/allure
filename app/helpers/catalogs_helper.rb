# frozen_string_literal: true

# Presentation of the course catalogs (docs/dev/CATALOGS.md).
module CatalogsHelper
  # The real world, or the virtual platform's own name.
  def catalog_practice_place_label(catalog)
    catalog.platform_entry&.name || t("catalogs.practice_places.real")
  end

  def catalog_practice_place_options
    [ [ t("catalogs.practice_places.real"), "" ] ] +
      Allure::Virtual::Platforms.all.map { |platform| [ platform.name, platform.key ] }
  end

  def catalog_state_badge(catalog)
    if catalog.active?
      tag.span(t("admin.catalogs.states.enabled"), class: "badge bg-success-lt")
    else
      tag.span(t("admin.catalogs.states.disabled"), class: "badge bg-secondary-lt")
    end
  end

  def catalog_kind_label(kind) = t("catalogs.kinds.#{kind}")

  def catalog_kind_options = Allure::Catalogs::Course::KINDS.map { |kind| [ catalog_kind_label(kind), kind ] }
end
