# frozen_string_literal: true

# The guided setup edits the account's existing settings in one ordered pass
# (docs/dev/SETUP.md). It stores no progress: only the one-time offer marker on
# the account exists, and every destination remains editable in Settings.
class SetupController < ApplicationController
  STEPS = %i[preferences sports enrichments privacy_zones sharing notifications].freeze
  STEP_EMBLEMS = {
    preferences: "adjustments",
    sports: "bike",
    enrichments: "wand",
    privacy_zones: "shield-lock",
    sharing: "users",
    notifications: "bell"
  }.freeze
  NOTIFICATION_KEYS = %i[
    notify_follow_requests notify_follow_accepted notify_publication_activated
    notify_auto_published notify_auto_publication_failed notify_reactions notify_comments
    notify_participation_requests notify_participation_confirmed notify_import_connections notify_webhooks
  ].freeze

  layout -> { helpers.hotwire_native_app? ? "application" : "setup" }

  before_action :set_account_and_steps

  def show
    case params[:step].to_s
    when ""
      @next_step_path = step_path(@steps.first)
    when "done"
      @current_step = :done
      @previous_step_path = step_path(@steps.last)
      @has_workouts = @user.workouts.exists?
    else
      key = params[:step].to_s.to_sym
      return redirect_to(setup_path) unless @steps.include?(key)

      prepare_step(key)
    end
  end

  def update
    key = params[:step].to_s.to_sym
    return redirect_to(setup_path) unless @steps.include?(key)

    prepare_step(key)
    advanced_without_saving = key == :privacy_zones
    unless advanced_without_saving || @user.update(step_params(key))
      return render :show, status: :unprocessable_content
    end

    enqueue_elevation_backfill if key == :enrichments
    destination = params[:stay].present? ? step_path(key) : @next_step_path
    redirect_to destination, status: :see_other
  end

  def create_privacy_zone
    prepare_step(:privacy_zones)
    @privacy_zone = @user.privacy_zones.new(privacy_zone_params.merge(active: true))
    if @privacy_zone.save
      redirect_to setup_path(step: :privacy_zones), status: :see_other, notice: t("setup.flash.zone_created")
    else
      @privacy_zones = @user.privacy_zones.order(active: :desc, created_at: :asc, id: :asc)
      render :show, status: :unprocessable_content
    end
  end

  private

  def set_account_and_steps
    @user = current_user
    @steps = available_steps
  end

  def available_steps
    STEPS.reject { |key| key == :enrichments && !enrichments_available? }
  end

  def enrichments_available?
    elevation_configured? || weather_enabled? || assistant_enabled?
  end

  def elevation_configured? = Allure::Elevation::Config.configured?
  def weather_enabled? = Allure::Weather::Config.enabled?
  def assistant_enabled? = Allure::Assistant::Config.enabled?

  def prepare_step(key)
    @current_step = key
    index = @steps.index(key)
    @step_index = index + 1
    @step_total = @steps.length
    previous = @steps[index - 1] if index.positive?
    @previous_step_path = step_path(previous) if previous
    following = @steps[@step_index]
    @next_step_path = following ? step_path(following) : step_path(:done)
    return unless key == :privacy_zones

    @privacy_zone ||= @user.privacy_zones.new(active: true, radius_meters: 100)
    @privacy_zones = @user.privacy_zones.order(active: :desc, created_at: :asc, id: :asc)
    @has_privacy_zones = @privacy_zones.any?
  end

  def step_path(key) = setup_path(step: key)

  def step_params(key)
    permitted = case key
    when :preferences
      keys = %i[locale unit_system time_zone week_start]
      keys << :theme unless helpers.hotwire_native_app?
      keys
    when :sports
      keys = User::SPORT_DEFAULT_KEYS.values.map { :"#{it}_id" }
      keys << :leaderboard_category
      keys
    when :enrichments
      enrichment_params
    when :sharing
      %i[profile_statistics_audience profile_records_audience discoverable]
    when :notifications
      NOTIFICATION_KEYS
    else
      []
    end
    params.fetch(:user, {}).permit(*permitted)
  end

  def enrichment_params
    [].tap do |keys|
      keys << :elevation_enrichment_enabled if elevation_configured?
      keys << :weather_enrichment_enabled if weather_enabled?
      keys.concat(%i[ai_enabled ai_summary_with_description]) if assistant_enabled?
    end
  end

  def enqueue_elevation_backfill
    return unless @user.saved_change_to_elevation_enrichment_enabled?(to: true) && elevation_configured?

    Segments::BackfillTerrainElevationJob.perform_later(user_id: @user.id)
  end

  def privacy_zone_params
    params.require(:privacy_zone).permit(:name, :latitude, :longitude, :radius_meters)
  end
end
