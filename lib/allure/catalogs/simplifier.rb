# frozen_string_literal: true

module Allure
  module Catalogs
    # Douglas–Peucker on `[longitude, latitude]` points, measured in metres on
    # a local equirectangular projection, for the bundled catalog data
    # (docs/dev/CATALOGS.md §7): a reference line keeps the points that carry
    # its shape and drops the ones a straight segment already describes. The
    # first and last points always stay. Returns the kept indexes, so a
    # parallel series (elevation) follows the same selection.
    module Simplifier
      METRES_PER_DEGREE = 111_320.0

      module_function

      def indexes(coordinates, tolerance_metres:)
        return (0...coordinates.length).to_a if coordinates.length <= 2

        origin_latitude = coordinates.sum(&:last) / coordinates.length
        scale = Math.cos(origin_latitude * Math::PI / 180.0)
        projected = coordinates.map { |longitude, latitude| [ longitude * METRES_PER_DEGREE * scale, latitude * METRES_PER_DEGREE ] }
        keep = Array.new(coordinates.length, false)
        keep[0] = keep[-1] = true
        stack = [ [ 0, coordinates.length - 1 ] ]
        until stack.empty?
          first, last = stack.pop
          next if last <= first + 1

          index, distance = farthest(projected, first, last)
          next if distance <= tolerance_metres

          keep[index] = true
          stack.push([ first, index ], [ index, last ])
        end
        keep.each_index.select { |index| keep[index] }
      end

      def farthest(points, first, last)
        ax, ay = points[first]
        bx, by = points[last]
        dx = bx - ax
        dy = by - ay
        length_squared = (dx * dx) + (dy * dy)
        best_index = first + 1
        best_distance = -1.0
        (first + 1...last).each do |index|
          px, py = points[index]
          distance = if length_squared.zero?
            Math.hypot(px - ax, py - ay)
          else
            ((dy * px) - (dx * py) + (bx * ay) - (by * ax)).abs / Math.sqrt(length_squared)
          end
          next unless distance > best_distance

          best_index = index
          best_distance = distance
        end
        [ best_index, best_distance ]
      end
    end
  end
end
