# frozen_string_literal: true

class SegmentsController < ApplicationController
  include MemberPagination
  prompts_guided_setup only: :index

  before_action :set_viewable_segment, only: :show
  before_action :set_owned_segment, only: %i[edit update destroy publish republish destroy_publication]
  before_action :set_source_workout, only: %i[new create]

  # The tabs of the course index (docs/dev/SEGMENTS.md §7.1). The legacy
  # `?kind=` values and the catalog `origin` map onto the tabs, the type filter
  # and the catalog page, so old links keep working.
  TABS = %w[discover mine favorites catalogs].freeze
  DEFAULT_TAB = "discover"
  # The kinds a course list can hold, in the order the type choices read.
  COURSE_TYPES = %w[segment route loop].freeze
  # The kinds a catalog holds (CATALOGS.md §9): one list at a time, picked by
  # the catalog page's `type`.
  CATALOG_TYPES = COURSE_TYPES

  helper_method :list_query

  def index
    if params[:kind].in?(%w[route loop])
      return redirect_to segments_path(tab: "mine", type: params[:kind]), status: :moved_permanently
    elsif params[:kind].in?(%w[discover segment])
      return redirect_to(params[:kind] == "discover" ? segments_path : segments_path(tab: "mine"),
                         status: :moved_permanently)
    elsif (catalog = legacy_catalog)
      return redirect_to segments_catalog_path(catalog.key, legacy_catalog_params), status: :moved_permanently
    end

    @tab = TABS.include?(params[:tab].to_s) ? params[:tab].to_s : DEFAULT_TAB

    case @tab
    when "discover" then load_discover
    when "mine" then load_mine
    when "favorites" then load_favorites
    when "catalogs" then load_catalogs
    end

    load_row_extras
  end

  # One catalog's courses (docs/dev/CATALOGS.md §9), one kind at a time. The
  # catalog is part of the address, so a sport filter or a sort never leaves
  # it; a disabled catalog answers 404 like its courses.
  def catalog
    @tab = "catalogs"
    @chosen_catalog = CourseCatalog.active.find_by!(key: params[:key].to_s)
    load_catalog_courses
    load_row_extras
  end

  def show
    @owner_view = @segment.user == current_user
    @publication = @segment.active_publication
    @publication_stale = @owner_view && @segment.publication_stale?
    if @owner_view && @segment.kind == "segment"
      @corridor_intersects = Segments::CorridorPreflight.intersects?(@segment)
    end
    # Every viewer only ever sees their own efforts here; the board is the
    # only cross-athlete surface (docs/dev/SEGMENTS.md).
    @efforts = if current_user
      @segment.segment_efforts
        .where(user: current_user)
        .includes(:workout, :sport)
        .order(:elapsed_time, :started_at, :id)
    else
      SegmentEffort.none
    end
    @effort_history = Allure::Segments::EffortHistory.new(
      @efforts.reject { |effort| effort.workout.records_excluded? || effort.workout.game_distance? }
    )
    @effort_places = Segments::PersonalPlaces.new(user: current_user, efforts: @efforts).call
    @opted_out = current_user && @segment.segment_opt_outs.exists?(user: current_user)
    # The board preview lives on the detail page (top 10 per sport); the full
    # board stays at /segments/:id/leaderboard. Only a shared course has one,
    # and each viewer reads their own (docs/dev/SEGMENTS.md).
    @board_scope = board_scope
    @board_sections = @segment.ranked? ? @segment.leaderboard_sections(viewer: current_user, scope: @board_scope) : []
    @standing = viewer_standing
    # A shared course counts the athletes this viewer sees ranked; a private
    # one is read by its owner alone (docs/dev/SEGMENTS.md).
    @participants_count = if @segment.ranked?
      Segments::Listing.participants_count(@segment, viewer: current_user)
    else
      @segment.participants_count
    end
    @reach = Segments::Reach.new(segment: @segment, user: current_user).call
    @favorited = current_user && @segment.segment_favorites.exists?(user: current_user)
    # The frozen course profile (docs/dev/SEGMENTS.md): a stored bounded
    # snapshot, never recomputed here. The chart endpoint serves the same
    # points; this is the text equivalent (DESIGN.md §15.1).
    @segment_chart_table = Allure::Segments::ElevationProfile.table(@segment)
  end

  def new
    @segment = current_user.segments.new(
      kind: "segment",
      visibility: "private",
      match_tolerance_meters: Segments::Creator::DEFAULT_MATCH_TOLERANCE_METERS,
      source_workout: @workout,
      sport: @workout.sport
    )
    @corridor_intersects = Segments::CorridorPreflight.intersects?(@segment)
  end

  def create
    @segment = Segments::Creator.new(
      user: current_user,
      workout: @workout,
      name: segment_params[:name],
      description: segment_params[:description],
      start_index: segment_params[:source_start_index],
      end_index: segment_params[:source_end_index],
      match_tolerance_meters: segment_params[:match_tolerance_meters],
      sport: selected_sport,
      visibility: segment_params[:visibility],
      zone_acknowledged: ActiveModel::Type::Boolean.new.cast(segment_params[:acknowledge_privacy_zones]) == true
    ).call

    if @segment.persisted?
      redirect_to segment_path(@segment), notice: t("segments.create.success")
    else
      # The failed draft carries the derived corridor, so the re-render can ask
      # for the privacy-zone acknowledgment the model refused.
      @corridor_intersects = Segments::CorridorPreflight.intersects?(@segment)
      render :new, status: :unprocessable_content
    end
  end

  def edit
    @corridor_intersects = Segments::CorridorPreflight.intersects?(@segment)
  end

  def update
    attributes = update_params
    @segment = Segments::Updater.new(
      segment: @segment,
      attributes: attributes.except("acknowledge_privacy_zones"),
      zone_acknowledged: ActiveModel::Type::Boolean.new.cast(attributes[:acknowledge_privacy_zones]) == true
    ).call
    if @segment.errors.empty?
      redirect_to segment_path(@segment), notice: t("segments.update.success")
    else
      @corridor_intersects = Segments::CorridorPreflight.intersects?(@segment)
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    Segments::SegmentDeletion.new(user: current_user, segment: @segment).call!
    redirect_to segments_path, notice: t("segments.destroy.success")
  end

  def publish
    Segments::Publisher.new(user: current_user, segment: @segment).call!
    redirect_to segment_path(@segment), notice: t("segments.publish.success")
  rescue Segments::Publisher::PublicationError => error
    redirect_to segment_path(@segment), alert: error.message
  end

  def republish
    if @segment.active_publication
      Segments::PublicationReplacement.new(user: current_user, segment: @segment).call!
    else
      Segments::Publisher.new(user: current_user, segment: @segment).call!
    end
    redirect_to segment_path(@segment), notice: t("segments.publish.republish.success")
  rescue Segments::Publisher::PublicationError => error
    redirect_to segment_path(@segment), alert: error.message
  end

  def destroy_publication
    Segments::PublicationWithdrawal.new(user: current_user, segment: @segment).call!
    redirect_to segment_path(@segment), notice: t("segments.publication.destroy.success")
  end

  private

  def list_query
    @list_query ||= if @chosen_catalog
      # A catalog page holds one kind at a time, already chosen by its own
      # `type`; the list query must not narrow it a second time.
      Segments::ListQuery.new(viewer: current_user, params: params.except(:type), kinds: CATALOG_TYPES)
    else
      case @tab
      when "mine"
        Segments::ListQuery.new(viewer: current_user, params:, kinds: COURSE_TYPES, default_sort: "last_desc")
      when "favorites"
        Segments::ListQuery.new(viewer: current_user, params:, kinds: COURSE_TYPES,
                                default_sort: "favorited_desc", extra_sorts: [ "favorited" ])
      else
        # Discover and the catalogs' cards resolve no list.
        Segments::ListQuery.new(viewer: current_user, params:, kinds: [ "segment" ])
      end
    end
  end

  # One batched read per page feeds every row's record and the viewer's
  # standing (docs/dev/SEGMENTS.md); a private course simply has no board.
  def load_row_extras
    @podiums = Segments::Podiums.new(rows: @segments, viewer: current_user).call
    @favorite_ids = Set.new(current_user.segment_favorites.where(segment_id: @segments.map(&:id)).pluck(:segment_id))
  end

  # The pre-catalog-page address of a catalog's list: `?tab=catalogs&origin=key`.
  def legacy_catalog
    return nil unless params[:tab].to_s == "catalogs" && params[:origin].present?

    CourseCatalog.active.find_by(key: params[:origin].to_s)
  end

  def legacy_catalog_params
    params.slice(:type, :sort, :sports).permit(:type, :sort, sports: []).to_h
  end

  # The type choices of a mixed list: the kinds it holds, counted before any
  # filter narrows it.
  def load_list(scope)
    @unfiltered_count = scope.count
    @type_counts = scope.group(:kind).count
    @practiced_sports = list_query.practiced_sports(scope)
    @pagy, @segments = member_pagy(list_query.resolve(scope.includes(:sport, :user, :catalog)), limit: 20)
  end

  def board_scope = Segments::Listing::SCOPES.include?(params[:board]) ? params[:board] : "everyone"

  # The viewer's best rank across the board's sport sections, derived from the
  # board already loaded: no extra query, and a private course has none. An
  # unlisted effort is reported by the detail tiles through @efforts. A viewer
  # who declared a category also reads their place in it, once the category
  # is offered on that ranking (docs/dev/SEGMENTS.md).
  def viewer_standing
    return nil unless current_user && @segment.ranked?

    @board_sections.filter_map do |_sport, efforts|
      index = efforts.index { |effort| effort.user_id == current_user.id }
      index && { rank: index + 1, total: efforts.size,
                 alone: efforts.size < Segments::Standings::MIN_PARTICIPANTS, **category_standing(efforts) }
    end.min_by { |row| row[:rank] }
  end

  def category_standing(efforts)
    category = current_user.leaderboard_category
    ranking = Segments::Categories.filter?(category) && Segments::Categories.ranking(efforts, category)
    return {} unless ranking

    { category:, category_rank: ranking.index { |effort| effort.user_id == current_user.id } + 1, category_total: ranking.size }
  end

  # The discover page (docs/dev/SEGMENTS.md): the map alone, showing every
  # course the viewer may see — the readable shared ones and their own, private
  # ones included — with no filter. Nothing here renders cards.
  def load_discover
    @discover_available = Segment
      .visible_to(current_user)
      .where(kind: "segment", active: true)
      .exists?
    nearby = Segments::NearbyQuery.new(viewer: current_user)
    @discover_map_center = discover_map_center
    # The « around your places » list is anchored when the viewer holds recent
    # positioned workouts; without anchors it follows the map's viewport
    # (docs/dev/SEGMENTS.md §7.1).
    @nearby_anchored = nearby.anchors.any?
    @segments = []
  end

  # The map opens on the viewer's own position when the browser grants it;
  # this is only the fallback underneath: the start point of the most recent
  # real-world workout. Virtual platforms have their own worlds, so a virtual-
  # only history has no real-world centre. Without any activity the client
  # keeps its default centre until the first payload fits.
  def discover_map_center
    # Check a bounded, newest-first set without loading each credit's source
    # separately: a non-real practice place simply moves to the next candidate.
    candidates = current_user.workouts
      .joins(:sport)
      .where(sports: { virtual: false })
      .order(started_at: :desc)
      .limit(Segments::NearbyQuery::ANCHOR_WORKOUTS)
      .includes(:sport, credited_from: :sport)
    workout = candidates.detect do |candidate|
      candidate.practice_place == Allure::Catalogs::PracticePlace::REAL && candidate.start_point.present?
    end
    return nil unless workout

    [ workout.start_point.x, workout.start_point.y ]
  end

  # « Mes parcours » (docs/dev/SEGMENTS.md §7.1): the courses the viewer
  # traversed — any owner, any catalog, any kind — and their own, inactive ones
  # included so they remain manageable. A member's routes and loops are private,
  # so only the viewer's own ever appear; the catalog's are public. Another
  # owner's inactive course is not offered.
  def load_mine
    scope = Segment
      .visible_to(current_user)
      .where("segments.user_id = :viewer OR EXISTS (SELECT 1 FROM segment_efforts se " \
             "WHERE se.segment_id = segments.id AND se.user_id = :viewer)", viewer: current_user.id)
    load_list(scope)
  end

  # The Catalogues tab (docs/dev/CATALOGS.md §9): every active catalog as a
  # card, grouped relevant → others. A card opens its own page (`#catalog`).
  def load_catalogs
    @catalog_groups = Catalogs::Relevance.new(viewer: current_user).groups
    @segments = []
  end

  # The Favoris tab (docs/dev/SEGMENTS.md §7.1): the courses the viewer
  # starred, any kind, most recently starred first. An unreadable course never
  # renders, whatever its row says.
  def load_favorites
    scope = Segment
      .visible_to(current_user)
      .where(id: current_user.segment_favorites.select(:segment_id))
    load_list(scope)
  end

  # One catalog's courses, one kind at a time (CATALOGS.md §9): the page's
  # `type` picks the kind, the first one the catalog holds (segments, then
  # routes, then loops) by default. Only active courses are listed, so a
  # version an import replaced never reappears.
  def load_catalog_courses
    base = Segment
      .visible_to(current_user)
      .where(catalog: @chosen_catalog, active: true)
    @type_counts = base.where(kind: CATALOG_TYPES).group(:kind).count
    @catalog_types = CATALOG_TYPES.select { @type_counts.fetch(it, 0).positive? }
    @default_catalog_type = @catalog_types.first || "segment"
    @catalog_type = @catalog_types.include?(params[:type].to_s) ? params[:type].to_s : @default_catalog_type
    scope = base.where(kind: @catalog_type)
    @unfiltered_count = scope.count
    @practiced_sports = list_query.practiced_sports(scope)
    @pagy, @segments = member_pagy(list_query.resolve(scope.includes(:sport, :user, :catalog)), limit: 20)
  end

  # The course itself is readable at its own `visibility` level; the board is
  # governed separately by `leaderboard_viewable_by?`. Denial is 404, never
  # 403 (docs/dev/SEGMENTS-FEDERATION.md).
  def set_viewable_segment
    @segment = Segment.find_by_short_id!(params[:id])
    raise ActiveRecord::RecordNotFound unless @segment.viewable_by?(current_user)
  rescue ArgumentError
    raise ActiveRecord::RecordNotFound
  end

  def set_owned_segment
    @segment = current_user.segments.find_by_short_id!(params[:id])
  rescue ArgumentError
    raise ActiveRecord::RecordNotFound
  end

  def set_source_workout
    @workout = current_user.workouts.positioned.find_by_short_id!(params[:workout_id])
  rescue ArgumentError
    raise ActiveRecord::RecordNotFound
  end

  def segment_params
    params.fetch(:segment, {}).permit(
      :name, :description, :source_start_index, :source_end_index, :match_tolerance_meters, :sport_id,
      :visibility, :acknowledge_privacy_zones
    )
  end

  def update_params
    params.require(:segment).permit(
      :name, :description, :match_tolerance_meters, :active, :visibility, :sport_id,
      :acknowledge_privacy_zones
    )
  end

  # A missing `sport_id` inherits the source workout's sport (older callers);
  # a blank one means every sport is eligible.
  def selected_sport
    return Segments::Creator::INHERIT_SPORT unless segment_params.key?(:sport_id)

    value = segment_params[:sport_id]
    return nil if value.blank?

    Sport.find(value)
  end
end
