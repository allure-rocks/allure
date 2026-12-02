# frozen_string_literal: true

module Segments
  # The Découvrir tab's « around your places » list (docs/dev/SEGMENTS.md
  # §7.1): readable active segments the viewer never traversed, within
  # NEARBY_RADIUS_METERS of the start points of their recent positioned
  # workouts. The anchors group by practice place — a catalog course is a
  # candidate only for the anchors of its own practice place (CATALOGS.md §3),
  # while a member course's geometry already carries its own world, so it
  # faces every anchor. A viewer without any positioned workout has no anchors
  # and the list falls back to the map's viewport, intersected like the
  # discover map and ordered by the courses most athletes run.
  #
  # Proximity is an ordering only: the query orders by distance and never
  # selects it, so no view can render a figure the privacy zones cannot back.
  # The anchor coordinates reach the SQL as bound parameters, never as text.
  class NearbyQuery
    RADIUS_METERS = 10_000
    ANCHOR_WORKOUTS = 100
    MAX_ROWS = 200

    # `bbox` is the fallback viewport (west, south, east, north) used when the
    # viewer holds no anchored workout.
    def initialize(viewer:, bbox: nil)
      @viewer = viewer
      @bbox = bbox
    end

    # An ordered relation of segments carrying `thumbnail_geojson` and
    # `row_sport_id`, ready for the nearby list's rendering.
    def call
      scope = Segment
        .visible_to(@viewer)
        .where(kind: "segment", active: true)
        .where.not(id: @viewer.segment_efforts.select(:segment_id))
        .select(
          "segments.*",
          "segments.sport_id AS row_sport_id",
          Arel.sql(thumbnail_select)
        )
        .limit(MAX_ROWS)

      anchors.empty? ? bbox_scope(scope) : anchored_scope(scope)
    end

    # `[longitude, latitude]` in the repository's own order; the start point is
    # a geography point, so `x` is the longitude. The anchors become one
    # EWKT MULTIPOINT, read through `ST_GeomFromEWKT(?)::geography` as a bound
    # parameter, so no value ever reaches the SQL as interpolated text.
    def self.ewkt(points)
      coordinates = points.map { |point| "(#{format('%f', point.x)} #{format('%f', point.y)})" }
      "SRID=4326;MULTIPOINT(#{coordinates.join(', ')})"
    end

    # The viewer's anchor workouts, most recent first, grouped by practice
    # place. `Catalogs::Relevance` (docs/dev/CATALOGS.md §9) reuses the same
    # set, so both surfaces read the same anchors.
    def anchors
      @anchors ||= @viewer.workouts.positioned
        .order(started_at: :desc)
        .limit(ANCHOR_WORKOUTS)
        .includes(:sport)
        .select(:id, :start_point, :sport_id, :source, :origin, :started_at)
        .filter_map do |workout|
          place = workout.practice_place
          next if place.nil?

          { place:, point: workout.start_point, sport_id: workout.sport_id }
        end
    end

    private

    # One OR branch per anchor group: the member courses face every anchor at
    # once, and each catalog group faces the anchors of its practice place.
    # The list holds the sports the anchors practiced (a runner is not shown
    # the climbing courses near their home) and, always, the all-sports
    # courses nobody ran yet (docs/dev/SEGMENTS.md §7.1). The anchor
    # geometries reach the SQL as bound EWKT, so every value binds.
    def anchored_scope(scope)
      clauses = [ "(segments.catalog_id IS NULL AND ST_DWithin(segments.geom, ST_GeomFromEWKT(?)::geography, #{RADIUS_METERS}))" ]
      binds = [ self.class.ewkt(anchors.map { |anchor| anchor[:point] }) ]
      anchors.group_by { |anchor| anchor[:place] }.each do |place, group|
        clauses << "(segments.catalog_id IN (?) AND ST_DWithin(segments.geom, ST_GeomFromEWKT(?)::geography, #{RADIUS_METERS}))"
        binds << CourseCatalog.active.where(platform: platform_for(place)).select(:id)
        binds << self.class.ewkt(group.map { |anchor| anchor[:point] })
      end

      scope
        .where("segments.sport_id IS NULL OR segments.sport_id IN (?)", anchor_sports)
        .where(clauses.join(" OR "), *binds)
        .order(Arel.sql(proximity_order), "segments.athletes_count DESC", "segments.id DESC")
    end

    # Without anchors the list follows the map's viewport, the discover map's
    # own intersect (docs/dev/SEGMENTS.md): most-run courses first.
    def bbox_scope(scope)
      return scope.none if @bbox.nil?

      scope.where(
        "segments.geom && ST_MakeEnvelope(?, ?, ?, ?, 4326)::geography",
        @bbox[0], @bbox[1], @bbox[2], @bbox[3]
      ).order("segments.athletes_count DESC", "segments.id DESC")
    end

    def catalog_ids_subquery(place)
      Segment.live_catalog_courses
        .where(catalog_id: CourseCatalog.active.where(platform: platform_for(place)).select(:id))
        .select(:catalog_id).to_sql
    end

    def platform_for(place)
      place == Allure::Catalogs::PracticePlace::REAL ? nil : place
    end

    # The sports the anchors practiced; the list keeps the all-sports courses
    # nobody ran yet under every sport.
    def anchor_sports
      @anchor_sports ||= anchors.filter_map { |anchor| anchor[:sport_id] }.uniq
    end

    def thumbnail_select
      "ST_AsGeoJSON(ST_SimplifyPreserveTopology(segments.geom::geometry, " \
        "GREATEST(segments.bounds[3] - segments.bounds[1], segments.bounds[4] - segments.bounds[2]) " \
        "* #{ListQuery::THUMBNAIL_TOLERANCE}), 5) AS thumbnail_geojson"
    end

    # The minimum distance to any anchor leads; the board's popularity breaks
    # the ties. The distance is never selected (docs/dev/SEGMENTS.md §7.1).
    # ORDER BY cannot bind, so the coordinates go as fixed-point number
    # literals (`%F`, no exponent) — RGeo's own floats, never text.
    def proximity_order
      points = anchors.map { |anchor| anchor[:point] }
      collection = points.map do |point|
        "ST_SetSRID(ST_MakePoint(#{format('%f', point.x)}::float8, #{format('%f', point.y)}::float8), 4326)"
      end
      "ST_Distance(segments.geom, ST_Collect(ARRAY[#{collection.join(', ')}])::geography) ASC"
    end
  end
end
