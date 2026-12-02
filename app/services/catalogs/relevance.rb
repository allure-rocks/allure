# frozen_string_literal: true

module Catalogs
  # The Catalogues tab's groups (docs/dev/CATALOGS.md §9): every active
  # catalog, ordered relevant → others, each card carrying its segment, route
  # and loop counts and the viewer's effort count.
  #
  # A catalog is relevant to the viewer when any of these holds:
  # - it is a virtual catalog and its platform is the practice place of one of
  #   the viewer's anchor workouts (the recent set `Segments::NearbyQuery`
  #   reads, so both surfaces agree);
  # - it is a real-world catalog and one of its courses lies within the
  #   nearby radius of one of those anchors;
  # - the viewer holds at least one effort on one of its courses.
  class Relevance
    Group = Data.define(:key, :catalogs)
    Card = Data.define(:catalog, :segments_count, :routes_count, :loops_count, :efforts_count)

    def initialize(viewer:)
      @viewer = viewer
    end

    def groups
      kind_counts = Segment.live_catalog_courses
        .where(kind: %w[segment route loop])
        .group(:catalog_id, :kind)
        .count
      effort_counts = @viewer.segment_efforts
        .joins(:segment)
        .merge(Segment.catalog_courses)
        .group("segments.catalog_id")
        .count

      by_place = anchor_places
      relevant = []
      others = []

      CourseCatalog.active.ordered.each do |catalog|
        card = Card.new(catalog:,
                        segments_count: kind_counts.fetch([ catalog.id, "segment" ], 0),
                        routes_count: kind_counts.fetch([ catalog.id, "route" ], 0),
                        loops_count: kind_counts.fetch([ catalog.id, "loop" ], 0),
                        efforts_count: effort_counts.fetch(catalog.id, 0))
        relevant?(catalog, by_place, effort_counts) ? relevant << card : others << card
      end
      [ Group.new(:relevant, relevant), Group.new(:others, others) ]
    end

    private

    def relevant?(catalog, by_place, effort_counts)
      return true if effort_counts.fetch(catalog.id, 0).positive?
      # A virtual catalog is relevant when the viewer plays its platform; its
      # courses share that world, so presence is the criterion.
      return by_place.key?(catalog.practice_place) if catalog.virtual?

      # A real-world catalog is relevant when one of its courses is within the
      # nearby radius of an anchor; the anchors already filtered the nearby
      # list, so this reads the same geometry the Découvrir tab showed. The
      # anchor geometry reaches the SQL as bound EWKT (NearbyQuery's own
      # helper), so no value is ever interpolated.
      ewkt = by_place[Allure::Catalogs::PracticePlace::REAL]
      return false if ewkt.nil?

      Segment.live_catalog_courses
        .where(catalog_id: catalog.id)
        .where(
          "ST_DWithin(segments.geom, ST_GeomFromEWKT(?)::geography, #{Segments::NearbyQuery::RADIUS_METERS})",
          ewkt
        )
        .exists?
    end

    # The practice places of the viewer's anchor workouts, each keyed to the
    # EWKT MULTIPOINT of that place's anchor points (NearbyQuery's own
    # helper).
    def anchor_places
      anchors = Segments::NearbyQuery.new(viewer: @viewer).anchors
      anchors.group_by { |anchor| anchor[:place] }.transform_values do |group|
        Segments::NearbyQuery.ewkt(group.map { |anchor| anchor[:point] })
      end
    end
  end
end
