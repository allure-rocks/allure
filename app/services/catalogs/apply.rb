# frozen_string_literal: true

module Catalogs
  # Applies reference courses to a catalog (docs/dev/CATALOGS.md §5), keyed on
  # `catalog_key` and idempotent:
  #
  # - an unknown key creates a course;
  # - a known key with the same geometry updates its name, description, kind,
  #   sport and tolerance in place, and keeps its efforts;
  # - a known key with a new geometry archives the live row with its efforts
  #   and creates a new one, which inherits the board opt-outs;
  # - with `archive_missing:` (a bundled release), a live key the data no
  #   longer carries is archived.
  #
  # When the catalog is enabled, the changed courses are backfilled once for
  # the whole catalog.
  class Apply
    Result = Data.define(:created, :updated, :replaced, :archived, :unchanged, :segment_ids) do
      def changed? = (created + updated + replaced + archived).positive?
    end

    Plan = Data.define(:course, :status, :segment)

    MATCHING_ATTRIBUTES = %i[kind sport match_tolerance_meters].freeze

    # Shared with the operator's course edit: returns the id to backfill, or
    # nil when only the presentation changed.
    def self.update_course(segment, attributes)
      segment.assign_attributes(attributes)
      rematch = MATCHING_ATTRIBUTES.any? { |attribute| segment.public_send("#{attribute == :sport ? :sport_id : attribute}_changed?") }
      segment.save!
      return nil unless rematch

      segment.segment_efforts.delete_all
      Segments::Refresh.call(segment)
      segment.id
    end

    def initialize(catalog:, courses:, archive_missing: false, backfill: true)
      @catalog = catalog
      @courses = courses
      @archive_missing = archive_missing
      @backfill = backfill
    end

    # What applying would do, without writing: one Plan per course, `new`,
    # `updated`, `replaced` or `unchanged`.
    def preview
      live = live_by_key
      @courses.map do |course|
        segment = live[course.key]
        status = if segment.nil? then "new"
        elsif segment.catalog_digest != course.digest then "replaced"
        elsif same_attributes?(segment, course) then "unchanged"
        else "updated"
        end
        Plan.new(course:, status:, segment:)
      end
    end

    def call
      counts = Hash.new(0)
      touched = []
      Segment.transaction do
        live = live_by_key
        @courses.each do |course|
          status, segment_id = apply(course, live[course.key])
          counts[status] += 1
          touched << segment_id if segment_id
        end
        if @archive_missing
          keys = @courses.map(&:key)
          live.each do |key, segment|
            next if keys.include?(key)

            segment.update!(active: false)
            counts[:archived] += 1
          end
        end
      end
      ids = touched
      Catalogs::BackfillJob.perform_later(@catalog, segment_ids: ids) if @backfill && @catalog.active? && ids.any?
      Result.new(created: counts[:created], updated: counts[:updated], replaced: counts[:replaced],
                 archived: counts[:archived], unchanged: counts[:unchanged], segment_ids: ids)
    end

    private

    def live_by_key
      @catalog.segments.where(active: true).index_by(&:catalog_key)
    end

    # The status and the course to backfill, if any. A new name or description
    # keeps the efforts as they are; a new kind, sport or tolerance changes
    # what matches, so the efforts are dropped and matched again.
    def apply(course, segment)
      if segment.nil?
        [ :created, create(course).id ]
      elsif segment.catalog_digest != course.digest
        segment.update!(active: false)
        replacement = create(course)
        copy_opt_outs(segment, replacement)
        copy_favorites(segment, replacement)
        [ :replaced, replacement.id ]
      elsif same_attributes?(segment, course)
        [ :unchanged, nil ]
      else
        [ :updated, update(segment, editable_attributes(course)) ]
      end
    end

    def update(segment, attributes)
      self.class.update_course(segment, attributes)
    end

    def create(course)
      attributes = Courses::CourseAttributes.new(course).call.merge(
        visibility: "public", catalog_key: course.key, catalog_digest: course.digest
      )
      @catalog.segments.create!(attributes)
    end

    def same_attributes?(segment, course)
      editable_attributes(course).all? do |attribute, value|
        current = segment.public_send(attribute)
        attribute == :sport ? current&.id == value&.id : current == value
      end
    end

    def editable_attributes(course)
      Courses::CourseAttributes.new(course).call.slice(:name, :description, :kind, :sport, :match_tolerance_meters)
    end

    def copy_opt_outs(from, to)
      rows = from.segment_opt_outs.pluck(:user_id).map do |user_id|
        { segment_id: to.id, user_id:, created_at: Time.current, updated_at: Time.current }
      end
      SegmentOptOut.insert_all(rows) if rows.any?
    end

    # The member's starred course survives its catalog's replacement like its
    # opt-outs do (docs/dev/CATALOGS.md §9).
    def copy_favorites(from, to)
      rows = from.segment_favorites.pluck(:user_id).map do |user_id|
        { segment_id: to.id, user_id:, created_at: Time.current }
      end
      SegmentFavorite.insert_all(rows) if rows.any?
    end
  end
end
