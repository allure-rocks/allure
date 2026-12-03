# frozen_string_literal: true

# A shared map-viewport parameter (docs/dev/SEGMENTS.md): the `bbox` read
# behind every map-driven list, parsed defensively. A malformed or nonsensical
# viewport is a client error, never a silent PostGIS failure. The envelope is
# bounded to the real coordinate space.
module BboxParam
  extend ActiveSupport::Concern

  private

  def parse_bbox
    values = params[:bbox].to_s.split(",").map { |value| Float(value, exception: false) }
    return nil unless values.length == 4 && values.all? { |value| value.is_a?(Float) && value.finite? }

    west, south, east, north = values
    return nil unless west.between?(-180, 180) && east.between?(-180, 180)
    return nil unless south.between?(-90, 90) && north.between?(-90, 90)
    return nil unless west < east && south < north

    values
  end
end
