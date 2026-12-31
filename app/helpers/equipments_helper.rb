# frozen_string_literal: true

module EquipmentsHelper
  def equipment_type_name(equipment_type)
    I18n.t("equipment_types.#{equipment_type.slug}", default: equipment_type.label)
  end

  def format_equipment_distance(total)
    total.to_f.positive? ? format_distance(total) : "—"
  end
end
