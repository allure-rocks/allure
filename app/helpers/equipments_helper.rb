# frozen_string_literal: true

module EquipmentsHelper
  def equipment_type_name(equipment_type)
    I18n.t("equipment_types.#{equipment_type.slug}", default: equipment_type.label)
  end

  def format_equipment_distance(total)
    total.to_f.positive? ? format_distance(total) : "—"
  end

  def equipment_type_icon_tag(equipment_type)
    tag.i(class: class_names("ti", "ti-#{Allure::EquipmentPalette.icon_for(equipment_type.slug)}"), aria: { hidden: true })
  end

  def equipment_type_tile_tag(equipment_type, size: :sm)
    size = %w[md lg sm xs].include?(size.to_s) ? size.to_s : "sm"
    tag.span(class: class_names("avatar", "avatar-square", "avatar-#{size}", "sport-tile", "equipment-type-tile"),
             aria: { hidden: true }) { equipment_type_icon_tag(equipment_type) }
  end
end
