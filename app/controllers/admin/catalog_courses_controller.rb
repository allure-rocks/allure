# frozen_string_literal: true

module Admin
  # One course of a local catalog (docs/dev/CATALOGS.md §6): the operator
  # corrects its name, description, kind, sport or tolerance, or removes it. A
  # new kind, sport or tolerance matches the course again; removing it deletes
  # its efforts.
  class CatalogCoursesController < BaseController
    before_action :set_course

    def edit
      @sports = sport_choices
    end

    def update
      backfill = Catalogs::Apply.update_course(@course, course_params)
      Catalogs::BackfillJob.perform_later(@catalog, segment_ids: [ backfill ]) if backfill && @catalog.active?
      Audit.record(actor: current_user, action: :catalog_course_updated, subject: @catalog,
                   metadata: { "key" => @catalog.key, "course" => @course.catalog_key })
      redirect_to admin_catalog_path(@catalog), notice: t("admin.catalogs.courses.flash.updated")
    rescue ActiveRecord::RecordInvalid
      @sports = sport_choices
      render :edit, status: :unprocessable_content
    end

    def destroy
      Audit.record(actor: current_user, action: :catalog_course_removed, subject: @catalog,
                   metadata: { "key" => @catalog.key, "course" => @course.catalog_key,
                               "efforts" => @course.segment_efforts.count })
      Segments::SegmentDeletion.new(segment: @course, catalog: @catalog).call!
      redirect_to admin_catalog_path(@catalog), notice: t("admin.catalogs.courses.flash.removed")
    end

    private

    def set_course
      @catalog = CourseCatalog.find_by!(key: params[:catalog_key])
      raise ActiveRecord::RecordNotFound unless @catalog.local?

      @course = @catalog.segments.where(active: true).find_by_short_id!(params[:id])
    rescue ArgumentError
      raise ActiveRecord::RecordNotFound
    end

    def course_params
      values = params.require(:segment).permit(:name, :description, :kind, :sport_id, :match_tolerance_meters)
      values[:kind] = @course.kind unless Allure::Catalogs::Course::KINDS.include?(values[:kind])
      values[:sport_id] = sport_choices.find { |sport| sport.id.to_s == values[:sport_id].to_s }&.id
      values
    end

    def sport_choices
      @sport_choices ||= Sport.where(active: true, virtual: @catalog.virtual?).order(:position).to_a
    end
  end
end
