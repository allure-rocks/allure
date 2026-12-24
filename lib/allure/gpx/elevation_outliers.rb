# frozen_string_literal: true

module Allure
  module Gpx
    # Some old watches write impossible altitudes for a minute or more. Unlike
    # an isolated spike, such a stretch survives the canonical elevation
    # filter and inflates 3D distance, ascent and climbs. This pass marks only
    # those readings as missing; positions, timestamps and other sensors stay.
    #
    # Valid readings are cut at impossible jumps and long gaps. Reliable pieces
    # are untouched, unreliable pieces beside a jump are discarded, and tiny
    # pieces far from the reliable neighbourhood are discarded too. The
    # all-or-nothing safeguards protect recordings without a reliable piece and
    # devices whose dropouts would otherwise remove most valid readings.
    #
    # See docs/dev/WORKOUT.md section 6.6 for the locked contract.
    module ElevationOutliers
      JUMP_MINIMUM_METRES = 50.0
      JUMP_RATE_METRES_PER_SECOND = 30.0
      JUMP_MINIMUM_DURATION_SECONDS = 1.0
      GAP_DURATION_SECONDS = 30.0

      RELIABLE_MINIMUM_READINGS = 10
      RELIABLE_MINIMUM_DURATION_SECONDS = 30.0
      SMALL_PIECE_MAXIMUM_READINGS = 3
      SMALL_PIECE_MINIMUM_DISTANCE_METRES = 400.0

      Reading = Data.define(:index, :point)
      Piece = Data.define(:readings, :jump_before, :jump_after) do
        def first = readings.first
        def last = readings.last
        def duration = last.point.time - first.point.time
      end

      module_function

      def filter(points)
        readings = valid_readings(points)
        return points if readings.empty?

        pieces = cut_pieces(readings)
        return points unless pieces.any? { |piece| reliable?(piece) }

        previous, following = nearest_reliable_pieces(pieces)
        discarded, discarded_count = discarded_readings(points.length, pieces, previous, following)
        return points if discarded_count * 2 > readings.length
        return points if discarded_count.zero?

        points.each_with_index.map do |point, index|
          discarded[index] ? point.with(elevation: nil) : point
        end
      end

      def valid_readings(points)
        points.each_with_index.filter_map do |point, index|
          Reading.new(index:, point:) if Elevation.valid?(point.elevation)
        end
      end

      def cut_pieces(readings)
        pieces = []
        current = [ readings.first ]
        jump_before = false

        readings.each_cons(2) do |previous, reading|
          boundary = cut_boundary(previous.point, reading.point)
          if boundary
            pieces << Piece.new(readings: current, jump_before:, jump_after: boundary == :jump)
            current = []
            jump_before = boundary == :jump
          end
          current << reading
        end

        pieces << Piece.new(readings: current, jump_before:, jump_after: false)
      end

      def cut_boundary(previous, current)
        duration = current.time - previous.time
        distance = (current.elevation - previous.elevation).abs
        if distance >= JUMP_MINIMUM_METRES &&
            distance >= JUMP_RATE_METRES_PER_SECOND * [ duration, JUMP_MINIMUM_DURATION_SECONDS ].max
          return :jump
        end
        return :gap if duration > GAP_DURATION_SECONDS

        nil
      end

      def reliable?(piece)
        piece.readings.length >= RELIABLE_MINIMUM_READINGS && piece.duration >= RELIABLE_MINIMUM_DURATION_SECONDS
      end

      # The nearest reliable piece on either side, excluding the piece itself.
      # Each direction is one pass; no piece is ever rescanned to find them.
      def nearest_reliable_pieces(pieces)
        previous = Array.new(pieces.length)
        following = Array.new(pieces.length)
        nearest = nil

        pieces.each_with_index do |piece, index|
          previous[index] = nearest
          nearest = index if reliable?(piece)
        end

        nearest = nil
        (pieces.length - 1).downto(0) do |index|
          following[index] = nearest
          nearest = index if reliable?(pieces[index])
        end

        [ previous, following ]
      end

      def discarded_readings(points_length, pieces, previous, following)
        discarded = Array.new(points_length, false)
        count = 0

        pieces.each_with_index do |piece, index|
          next if reliable?(piece)
          next unless discard?(piece, pieces, previous[index], following[index])

          piece.readings.each do |reading|
            discarded[reading.index] = true
            count += 1
          end
        end

        [ discarded, count ]
      end

      def discard?(piece, pieces, previous, following)
        return true if piece.jump_before || piece.jump_after
        return false if piece.readings.length > SMALL_PIECE_MAXIMUM_READINGS

        distances = []
        if previous
          distances << (piece.first.point.elevation - pieces[previous].last.point.elevation).abs
        end
        if following
          distances << (piece.last.point.elevation - pieces[following].first.point.elevation).abs
        end

        distances.any? && distances.all? { |distance| distance >= SMALL_PIECE_MINIMUM_DISTANCE_METRES }
      end
    end
  end
end
