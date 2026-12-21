# frozen_string_literal: true

module PrivacyZonesHelper
  def zone_picker_form_data(focus_search:)
    {
      controller: "zone-picker",
      action: "allure:theme-changed@window->zone-picker#themeChanged",
      zone_picker_style_url_value: map_style_url,
      zone_picker_style_url_dark_value: map_dark_style_url,
      zone_picker_unit_system_value: current_user&.unit_system || "metric",
      zone_picker_locale_value: map_control_locale.to_json,
      zone_picker_region_label_value: t("privacy_zones.form.map_title"),
      zone_picker_basemap_theme_value: basemap_theme_preference,
      zone_picker_search_url_value: search_privacy_zones_path,
      zone_picker_focus_search_value: focus_search,
      zone_picker_search_messages_value: zone_search_messages.to_json
    }
  end

  def zone_search_messages
    {
      searching: t("privacy_zones.form.search.searching"),
      empty: t("privacy_zones.form.search.empty"),
      too_short: t("privacy_zones.form.search.too_short"),
      unavailable: t("privacy_zones.form.search.unavailable"),
      selected: t("privacy_zones.form.search.selected", label: "%{label}")
    }
  end
end
