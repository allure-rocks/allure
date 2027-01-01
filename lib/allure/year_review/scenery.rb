# frozen_string_literal: true

module Allure
  module YearReview
    # Deterministic geometry for the story's background artwork: organic ridge
    # lines, snow caps and shaded faces, rolling hills, a trail that narrows
    # into the distance, contour loops and pines. Pure values in SVG user units
    # (y grows downwards): the same seed always draws the same landscape.
    module Scenery
      module_function

      # A fractal ridge through the control points. The control points stay
      # exact, so a summit can be addressed by its coordinates afterwards.
      def ridge(controls, seed:, detail: 4, roughness: 0.16)
        random = Random.new(seed)
        points = controls.map { |x, y| [ x.to_f, y.to_f ] }

        detail.times do |level|
          points = points.each_cons(2).flat_map do |(x1, y1), (x2, y2)|
            offset = (random.rand - 0.5) * (x2 - x1).abs * roughness * (0.9**level)
            [ [ x1, y1 ], [ (x1 + x2) / 2.0, ((y1 + y2) / 2.0) + offset ] ]
          end << points.last
        end

        points
      end

      # The ridge closed down to the base line.
      def area(points, base)
        "#{line(points)} L #{format_point([ points.last[0], base ])} L #{format_point([ points.first[0], base ])} Z"
      end

      def line(points)
        "M #{points.map { |point| format_point(point) }.join(' L ')}"
      end

      # The snow lying within +depth+ of a summit, with a ragged lower edge.
      def snow_cap(points, summit, depth:, seed:)
        index = nearest_index(points, summit)
        top = points[index]
        left = walk(points, index, -1, top[1] + depth)
        right = walk(points, index, 1, top[1] + depth)
        random = Random.new(seed)
        start_x = points[right][0]
        span = start_x - points[left][0]
        teeth = 6
        edge = (1...teeth).map do |step|
          x = start_x - (span * step / teeth)
          y = top[1] + depth * (step.odd? ? 0.45 + (random.rand * 0.2) : 0.92 + (random.rand * 0.35))
          [ x, [ y, height_at(points, x) + 4 ].max ]
        end

        "#{line(points[left..right] + edge)} Z"
      end

      # The face turned away from the light: down the right flank, across in a
      # broken edge to a foot below it, back up a crease under the summit.
      def shade(points, summit, depth:, seed:, lean: 0.22)
        index = nearest_index(points, summit)
        top = points[index]
        right = walk(points, index, 1, top[1] + depth)
        random = Random.new(seed)
        finish = points[right]
        foot = [ top[0] + ((finish[0] - top[0]) * lean), top[1] + (depth * 1.55) ]
        lower = [ 0.3, 0.55, 0.8 ].each_with_index.map do |ratio, step|
          [ finish[0] + ((foot[0] - finish[0]) * ratio),
            finish[1] + ((foot[1] - finish[1]) * ratio) + ((step.odd? ? -1 : 1) * random.rand * depth * 0.14) ]
        end
        crease = [ 0.72, 0.46, 0.22 ].map do |ratio|
          [ top[0] + ((foot[0] - top[0]) * ratio) + ((random.rand - 0.5) * depth * 0.14),
            top[1] + ((foot[1] - top[1]) * ratio) ]
        end

        "#{line(points[index..right] + lower + [ foot ] + crease)} Z"
      end

      # A rounded cumulus sitting on the line at +y+.
      def cloud(x, y, width)
        height = width * 0.42
        at = ->(dx, dy) { format_point([ x + (width * dx), y - (height * dy) ]) }
        curves = [
          [ at.(0.02, 0.0), at.(0.0, 0.34), at.(0.2, 0.34) ],
          [ at.(0.2, 0.86), at.(0.46, 0.98), at.(0.55, 0.62) ],
          [ at.(0.66, 0.84), at.(0.84, 0.66), at.(0.81, 0.4) ],
          [ at.(1.01, 0.44), at.(1.03, 0.02), at.(0.88, 0.0) ]
        ]

        "M #{at.(0.14, 0.0)} #{curves.map { |curve| "C #{curve.join(' ')}" }.join(' ')} Z"
      end

      # A smooth Catmull-Rom curve through the points, sampled.
      def smooth(controls, samples: 16)
        points = controls.map { |x, y| [ x.to_f, y.to_f ] }
        extended = [ points.first ] + points + [ points.last ]
        sampled = extended.each_cons(4).flat_map do |p0, p1, p2, p3|
          (0...samples).map { |step| catmull_rom(p0, p1, p2, p3, step.to_f / samples) }
        end
        sampled << points.last
      end

      # A ribbon along the smooth centre line, +from+ wide at its start and
      # +to+ wide at its end: a path seen going away.
      def ribbon(centre, from:, to:)
        lengths = [ 0.0 ]
        centre.each_cons(2) { |a, b| lengths << lengths.last + Math.hypot(b[0] - a[0], b[1] - a[1]) }
        total = lengths.last
        left = []
        right = []

        centre.each_with_index do |(x, y), index|
          before = centre[[ index - 1, 0 ].max]
          after = centre[[ index + 1, centre.length - 1 ].min]
          dx = after[0] - before[0]
          dy = after[1] - before[1]
          norm = Math.hypot(dx, dy)
          norm = 1.0 if norm.zero?
          progress = lengths[index] / total
          half = (from + ((to - from) * (1 - ((1 - progress)**1.7)))) / 2.0
          left << [ x - (dy / norm * half), y + (dx / norm * half) ]
          right << [ x + (dy / norm * half), y - (dx / norm * half) ]
        end

        "#{line(left + right.reverse)} Z"
      end

      # A closed organic loop, one line of a contour map.
      def contour(cx, cy, radius, seed:, wobble: 0.16, stretch: 1.0)
        random = Random.new(seed)
        count = 9
        points = Array.new(count) do |index|
          angle = index * 2 * Math::PI / count
          reach = radius * (1 + ((random.rand - 0.5) * wobble * 2))
          [ cx + (Math.cos(angle) * reach * stretch), cy + (Math.sin(angle) * reach) ]
        end

        closed_curve(points)
      end

      # A slender conifer of three tiers, its foot at (x, y).
      def pine(x, y, height)
        width = height * 0.46
        tiers = [ [ 1.0, 0.0 ], [ 0.74, 0.42 ], [ 0.46, 0.62 ], [ 0.62, 0.34 ], [ 0.3, 0.34 ] ]
        left = [
          [ x, y - height ],
          [ x - (width * 0.28), y - (height * tiers[2][1]) ],
          [ x - (width * 0.14), y - (height * 0.62) ],
          [ x - (width * 0.4), y - (height * 0.32) ],
          [ x - (width * 0.2), y - (height * 0.33) ],
          [ x - (width * 0.5), y - (height * 0.08) ]
        ]
        right = left.drop(1).reverse.map { |px, py| [ (2 * x) - px, py ] }

        "#{line(left + [ [ x, y - (height * 0.06) ] ] + right)} Z"
      end

      # The ridge's height at +x+, for standing something on it.
      def height_at(points, x)
        after = points.bsearch_index { |point| point[0] >= x }
        return points.last[1] unless after
        return points.first[1] if after.zero?

        x1, y1 = points[after - 1]
        x2, y2 = points[after]
        return y2 if x2 == x1

        y1 + ((y2 - y1) * (x - x1) / (x2 - x1))
      end

      def nearest_index(points, target)
        points.each_index.min_by { |index| Math.hypot(points[index][0] - target[0], points[index][1] - target[1]) }
      end

      # The farthest index reached from +index+ before the flank drops below
      # +limit+ or turns back up into the next summit.
      def walk(points, index, step, limit)
        current = index
        lowest = points[index][1]
        loop do
          candidate = current + step
          break if candidate.negative? || candidate >= points.length

          y = points[candidate][1]
          break if y > limit || y < lowest - ((limit - points[index][1]) * 0.45)

          lowest = [ lowest, y ].max
          current = candidate
        end
        current
      end

      def catmull_rom(p0, p1, p2, p3, t)
        [ 0, 1 ].map do |axis|
          0.5 * ((2 * p1[axis]) + ((-p0[axis] + p2[axis]) * t) +
            (((2 * p0[axis]) - (5 * p1[axis]) + (4 * p2[axis]) - p3[axis]) * (t**2)) +
            ((-p0[axis] + (3 * p1[axis]) - (3 * p2[axis]) + p3[axis]) * (t**3)))
        end
      end

      def closed_curve(points)
        count = points.length
        segments = (0...count).map do |index|
          p0, p1, p2, p3 = [ -1, 0, 1, 2 ].map { |step| points[(index + step) % count] }
          first = [ p1[0] + ((p2[0] - p0[0]) / 6.0), p1[1] + ((p2[1] - p0[1]) / 6.0) ]
          second = [ p2[0] - ((p3[0] - p1[0]) / 6.0), p2[1] - ((p3[1] - p1[1]) / 6.0) ]
          "C #{format_point(first)} #{format_point(second)} #{format_point(p2)}"
        end

        "M #{format_point(points.first)} #{segments.join(' ')} Z"
      end

      def format_point(point) = format("%.1f %.1f", point[0], point[1])
    end
  end
end
