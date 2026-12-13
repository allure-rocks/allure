# frozen_string_literal: true

module Segments
  # The segment index's list query (docs/dev/SEGMENTS.md §7.1, DESIGN.md
  # §20.6): the origin filter and the canonical sort key, parsed once from
  # request params, applied to the viewer's visible courses of one tab's
  # kinds.
  #
  # The list has one row per course and sport: a course with a sport is one
  # row; an all-sports course is one row per sport it was run in — on the
  # board the viewer reads, or by the viewer — each with that sport's record
  # and the viewer's best, and a single « Tous les sports » row while nobody
  # ran it. Each row carries `row_sport_id`. A sport filter keeps the rows of
  # the chosen sports and the all-sports courses nobody ran yet. Missing
  # values (no ascent, no record, no effort of the viewer's) sort last in both
  # directions.
  class ListQuery
    SORTS = %w[last created name distance ascent grade record best].freeze
    DIRECTIONS = %w[asc desc].freeze
    # `favorited` exists only where a favorites list is resolved (§7.1); it is
    # never offered by the other tabs' sort selects.
    EXTRA_SORTS = %w[favorited].freeze
    SORT_KEYS = (SORTS.flat_map { |field| [ "#{field}_desc", "#{field}_asc" ] } +
                    EXTRA_SORTS.flat_map { |field| [ "#{field}_desc", "#{field}_asc" ] }).freeze
    DEFAULT_SORT = "created_desc"
    CREATED_FILTER = "created"
    ROW_SPORT = "COALESCE(segments.sport_id, row_sports.sport_id)"

    # The course glyph's simplification tolerance, as a fraction of the
    # course's larger bounding-box side: about one pixel of the drawn glyph.
    THUMBNAIL_TOLERANCE = 1.0 / 60

    # `kinds` is the tab's set of course kinds; `default_sort` is the tab's own
    # initial sort (`last_desc` on Mes parcours, `created_desc` elsewhere).
    def initialize(viewer:, params:, kinds: %w[segment], default_sort: DEFAULT_SORT, extra_sorts: [])
      @viewer = viewer
      @params = params
      @kinds = kinds
      @default_sort = default_sort
      @extra_sorts = extra_sorts
    end

    def resolve(scope)
      scope = apply_catalog(scope)
      scope = apply_type(scope)
      scope = expand_sports(scope)
      scope = apply_sport(scope)
      scope = apply_sort(scope)
      scope.select(
        "segments.*",
        Arel.sql("#{ROW_SPORT} AS row_sport_id"),
        Arel.sql(
          "ST_AsGeoJSON(ST_SimplifyPreserveTopology(segments.geom::geometry, " \
          "GREATEST(segments.bounds[3] - segments.bounds[1], segments.bounds[4] - segments.bounds[2]) " \
          "* #{THUMBNAIL_TOLERANCE}), 5) AS thumbnail_geojson"
        )
      )
    end

    # The sports of the unfiltered rows, most frequent first; the all-sports
    # rows nobody ran are counted under none of them.
    def practiced_sports(scope)
      counts = expand_sports(apply_type(apply_catalog(scope))).unscope(:order, :select).where(Arel.sql("#{ROW_SPORT} IS NOT NULL"))
        .group(Arel.sql(ROW_SPORT)).count
      Sport.where(id: counts.keys).to_a
        .sort_by { |sport| [ -counts.fetch(sport.id), sport.position ] }
        .map { |sport| { sport:, count: counts.fetch(sport.id) } }
    end

    def sport_ids
      Array(@params[:sports]).map(&:to_s).select { |id| id.match?(/\A\d+\z/) }.uniq
    end

    # The catalogs the list can be narrowed to: the enabled ones holding a
    # course of one of the tab's kinds (docs/dev/CATALOGS.md §9).
    def catalogs
      @catalogs ||= CourseCatalog.active
        .where(id: Segment.live_catalog_courses.where(kind: @kinds).select(:catalog_id))
        .ordered.to_a
    end

    # « Créés par moi » keeps the viewer's own courses, a catalog key keeps
    # that catalog's, and nothing keeps everything the tab's scope holds.
    def origin_filter
      value = @params[:origin].to_s
      return nil if value.blank?
      return value if value == CREATED_FILTER || catalogs.any? { |catalog| catalog.key == value }

      nil
    end

    # The kind of course the list is narrowed to (`type` names it): offered only
    # where the tab mixes several kinds, and an unknown value reads as every
    # kind, like an unknown origin.
    def type_filter
      value = @params[:type].to_s
      return nil unless @kinds.many? && @kinds.include?(value)

      value
    end

    # A member's routes and loops are never shared, so they have no board and
    # no record to sort by; a catalog's are ranked (docs/dev/CATALOGS.md §4).
    def records? = @kinds.include?("segment") || (catalogs.any? && origin_filter != CREATED_FILTER)

    def sort_keys
      keys = SORT_KEYS.reject do |key|
        key.start_with?("favorited_") || (key.start_with?("record_") && !records?)
      end
      keys += EXTRA_SORTS.flat_map { |field| [ "#{field}_desc", "#{field}_asc" ] } if @extra_sorts.any?
      keys
    end

    def default_sort = @default_sort

    def sort_key
      key = @params[:sort].to_s
      sort_keys.include?(key) ? key : default_sort
    end

    def sort = sort_key.rpartition("_").first
    def direction = sort_key.rpartition("_").last

    private

    # The sports an all-sports course was run in: the efforts on the board the
    # viewer reads, plus the viewer's own.
    def expand_sports(scope)
      visible = Listing.all_eligible(viewer: @viewer).unscope(:order)
        .select("segment_efforts.segment_id", "segment_efforts.sport_id")
      own = SegmentEffort.where(user_id: @viewer.id).select(:segment_id, :sport_id)
      scope.joins(
        "LEFT JOIN (SELECT DISTINCT segment_id, sport_id FROM ((#{visible.to_sql}) UNION (#{own.to_sql})) " \
        "AS run_sports) AS row_sports ON segments.sport_id IS NULL AND row_sports.segment_id = segments.id"
      )
    end

    def apply_catalog(scope)
      case origin_filter
      when nil then scope
      when CREATED_FILTER then scope.where(user_id: @viewer.id)
      else scope.where(catalog_id: catalogs.find { |catalog| catalog.key == origin_filter }.id)
      end
    end

    def apply_type(scope)
      type_filter ? scope.where(kind: type_filter) : scope
    end

    def apply_sport(scope)
      ids = sport_ids
      return scope if ids.empty?

      scope.where("#{ROW_SPORT} IN (?) OR #{ROW_SPORT} IS NULL", ids.map(&:to_i))
    end

    def apply_sort(scope)
      dir = direction == "asc" ? "ASC" : "DESC"
      tie_break = [ Arel.sql("segments.id DESC"), Arel.sql("#{ROW_SPORT} ASC NULLS FIRST") ]
      case sort
      when "last"
        scope
          .joins("LEFT JOIN (#{viewer_last_times.to_sql}) AS viewer_last ON viewer_last.segment_id = segments.id " \
                 "AND viewer_last.sport_id = #{ROW_SPORT}")
          .order(Arel.sql("viewer_last.last_at #{dir} NULLS LAST"), *tie_break)
      when "favorited"
        scope
          .joins("LEFT JOIN segment_favorites AS viewer_favorites " \
                 "ON viewer_favorites.segment_id = segments.id AND viewer_favorites.user_id = #{@viewer.id.to_i}")
          .order(Arel.sql("viewer_favorites.created_at #{dir} NULLS LAST"), *tie_break)
      when "record"
        scope
          .joins("LEFT JOIN (#{record_times.to_sql}) AS segment_records ON segment_records.segment_id = segments.id " \
                 "AND segment_records.sport_id = #{ROW_SPORT}")
          .order(Arel.sql("segment_records.record_time #{dir} NULLS LAST"), *tie_break)
      when "best"
        scope
          .joins("LEFT JOIN (#{viewer_best_times.to_sql}) AS viewer_bests ON viewer_bests.segment_id = segments.id " \
                 "AND viewer_bests.sport_id = #{ROW_SPORT}")
          .order(Arel.sql("viewer_bests.best_time #{dir} NULLS LAST"), *tie_break)
      when "name"
        scope.order(Arel.sql("LOWER(segments.name) #{dir}"), *tie_break)
      else
        # The elevation column shows the leading figure (ascent or descent) and
        # the grade sorts by steepness, a descent as steep as a climb.
        expression = {
          "created" => "segments.created_at",
          "distance" => "segments.distance",
          "ascent" => "GREATEST(segments.ascent, segments.descent)",
          "grade" => "ABS(segments.average_grade)"
        }.fetch(sort)
        scope.order(Arel.sql("#{expression} #{dir} NULLS LAST"), *tie_break)
      end
    end

    # The date of the viewer's own latest effort per course and sport: the
    # « Plus récemment parcourus » sort of Mes parcours (docs/dev/SEGMENTS.md
    # §7.1).
    def viewer_last_times
      SegmentEffort
        .joins(:workout)
        .where(user_id: @viewer.id)
        .group("segment_efforts.segment_id", "segment_efforts.sport_id")
        .select("segment_efforts.segment_id AS segment_id", "segment_efforts.sport_id AS sport_id",
                "MAX(workouts.started_at) AS last_at")
    end

    # The best time per course and sport on the board the viewer reads.
    def record_times
      Listing.all_eligible(viewer: @viewer)
        .unscope(:order)
        .group("segment_efforts.segment_id", "segment_efforts.sport_id")
        .select("segment_efforts.segment_id AS segment_id", "segment_efforts.sport_id AS sport_id",
                "MIN(segment_efforts.elapsed_time) AS record_time")
    end

    def viewer_best_times
      SegmentEffort
        .where(user_id: @viewer.id)
        .where(workout_id: Workout.distance_records_eligible.select(:id))
        .group(:segment_id, :sport_id)
        .select("segment_efforts.segment_id AS segment_id", "segment_efforts.sport_id AS sport_id",
                "MIN(segment_efforts.elapsed_time) AS best_time")
    end
  end
end
