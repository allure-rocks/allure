# frozen_string_literal: true

# A member's planned-GPX import (docs/dev/SEGMENTS.md §4.4). The upload is
# parsed before it is stored, then waits as an owner-bound, short-lived blob
# between the preview and the confirmation. Nothing is written to `segments`
# until the member confirms the preview.
class RouteImportsController < ApplicationController
  BLOB_PURPOSE = :member_route_import
  BLOB_LIFETIME = 1.day

  Plan = Data.define(:course, :existing)

  before_action :set_sports

  def new
    @errors = []
    @rejections = []
  end

  def create
    file = params[:file]
    return render_new([ t("route_imports.errors.missing") ]) unless file.respond_to?(:read)
    return render_new([ t("route_imports.errors.not_gpx") ]) unless File.extname(file.original_filename.to_s).downcase == ".gpx"
    return render_new([ t("route_imports.errors.too_large") ]) if file.size.to_i > Allure::Courses::FileReader::MAX_BYTES

    result = Allure::Courses::FileReader.read(file.tap(&:rewind), filename: file.original_filename)
    return render_new([ t("route_imports.errors.no_valid") ], result.rejections) if result.courses.empty?

    file.rewind
    blob = ActiveStorage::Blob.create_and_upload!(
      io: file,
      filename: file.original_filename.to_s.first(120),
      content_type: file.content_type.presence || "application/gpx+xml",
      metadata: { user_id: current_user.id }
    )
    ActiveStorage::PurgeJob.set(wait: BLOB_LIFETIME).perform_later(blob)
    redirect_to preview_route_imports_path(blob: signed_blob_id(blob))
  rescue Allure::Courses::FileReader::InvalidFileError => error
    render_new([ t("route_imports.errors.#{error.message}") ])
  end

  def preview
    load_preview(import_blob)
    render :preview
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    redirect_to new_route_import_path, alert: t("route_imports.errors.expired")
  rescue Allure::Courses::FileReader::InvalidFileError => error
    redirect_to new_route_import_path, alert: t("route_imports.errors.#{error.message}")
  end

  def confirm
    blob = import_blob
    load_preview(blob)
    courses = corrected_courses(@result.courses)
    return render(:preview, status: :unprocessable_content) if @errors.any?
    return render_no_selection if courses.empty?

    outcomes = []
    Segment.transaction do
      courses.each do |course|
        outcome = Segments::PlannedRouteImporter.new(user: current_user, course:, import_key: course.digest).call
        outcomes << outcome
        raise ActiveRecord::Rollback unless outcome.success?
      end
    end

    if outcomes.any? { |outcome| !outcome.success? }
      @errors << t("route_imports.errors.invalid")
      return render(:preview, status: :unprocessable_content)
    end

    blob.purge_later
    redirect_to segments_path(tab: "mine", type: "route"), notice: import_notice(outcomes)
  rescue Segments::PlannedRouteImporter::ImportConflict
    @errors << t("route_imports.errors.key_reused")
    render :preview, status: :unprocessable_content
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    redirect_to new_route_import_path, alert: t("route_imports.errors.expired")
  rescue Allure::Courses::FileReader::InvalidFileError => error
    redirect_to new_route_import_path, alert: t("route_imports.errors.#{error.message}")
  end

  def cancel
    import_blob.purge_later
    redirect_to new_route_import_path, notice: t("route_imports.cancel.success")
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    redirect_to new_route_import_path, alert: t("route_imports.errors.expired")
  end

  private

  def import_notice(outcomes)
    created = outcomes.count(&:created?)
    unchanged = outcomes.count { |outcome| outcome.status == :unchanged }
    return t("route_imports.confirm.nothing_new", count: unchanged) if created.zero?

    t("route_imports.confirm.success",
      summary: helpers.counted_parts("route_imports.confirm.parts", created:, unchanged:))
  end

  def set_sports
    @sports = Sport.alphabetical.to_a
  end

  def render_new(errors, rejections = [])
    @errors = errors
    @rejections = rejections
    render :new, status: :unprocessable_content
  end

  def render_no_selection
    @errors << t("route_imports.errors.no_selection")
    render :preview, status: :unprocessable_content
  end

  def signed_blob_id(blob)
    blob.signed_id(purpose: BLOB_PURPOSE, expires_in: BLOB_LIFETIME)
  end

  def import_blob
    blob = ActiveStorage::Blob.find_signed!(params[:blob].to_s, purpose: BLOB_PURPOSE)
    owner_id = blob.metadata["user_id"] || blob.metadata[:user_id]
    raise ActiveRecord::RecordNotFound unless owner_id.to_s == current_user.id.to_s

    blob
  end

  def load_preview(blob)
    @blob = blob
    @blob_token = params[:blob].to_s
    @result = blob.open do |io|
      Allure::Courses::FileReader.read(io, filename: blob.filename.to_s)
    end
    @rejections = @result.rejections
    @errors = []
    @plans = @result.courses.map do |course|
      Plan.new(course:, existing: current_user.segments.where(kind: "route").find_by(import_digest: course.digest))
    end
  end

  # The preview's corrections are positional, as in the catalog import. Only
  # checked rows are imported; an existing row is never rewritten by a retry.
  def corrected_courses(courses)
    entries = params.fetch(:courses, {})
    courses.each_with_index.filter_map do |course, index|
      entry = entries[index.to_s]
      next unless entry.respond_to?(:[]) && entry[:include] == "1"

      name = entry[:name].to_s.strip.presence || course.name
      if name.length > 120
        @errors << t("route_imports.errors.name_too_long")
        name = course.name
      end
      slug = entry[:sport].to_s
      sport = slug.blank? ? nil : Sport.find_by(slug:, active: true)
      @errors << t("route_imports.errors.unknown_sport") if slug.present? && sport.nil?
      course.with(name:, kind: "route", sport_slug: sport&.slug)
    end
  end
end
