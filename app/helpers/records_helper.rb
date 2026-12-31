# frozen_string_literal: true

module RecordsHelper
  # The name of a classic record type or of a best-effort distance.
  def record_label(record)
    if record.is_a?(EffortRecord)
      t("records.distances.#{record.distance_key}")
    elsif record.is_a?(PowerRecord)
      t("records.power.#{record.duration_key}")
    else
      t("records.types.#{record.record_type.downcase}")
    end
  end

  # Formats a stored SI record value in the viewer's unit system.
  def format_record_value(record)
    return format_duration(record.duration_seconds) if record.is_a?(EffortRecord)
    return format_power(record.average_power) if record.is_a?(PowerRecord)

    case record.record_type
    when "AP", "BP" then format_pace(record.value, sport: record.sport)
    when "AS", "MS" then format_speed(record.value)
    when "FD" then record.value.to_f.positive? ? format_distance(record.value) : "—"
    when "HA", "MC" then format_elevation(record.value)
    when "LD" then format_duration(record.value)
    end
  end
end
