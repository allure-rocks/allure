# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Segments" do
  let(:user) { create(:user) }
  let(:sport) { create(:sport) }
  let(:workout) { create(:workout, user:, sport:, title: "Source workout", points_count: 3, distance: 200.0) }

  def sign_in_user(u = user)
    post session_path, params: { email_address: u.email_address, password: "allure-test-password" }
  end

  def add_source_points
    create(
      :track_segment,
      workout:,
      position: 0,
      distance: 200.0,
      points: [
        { "t" => 0, "d" => 0.0, "lat" => 45.0710, "lon" => 6.4074, "ele" => 100.0 },
        { "t" => 30, "d" => 100.0, "lat" => 45.0710, "lon" => 6.4084, "ele" => 105.0 },
        { "t" => 60, "d" => 200.0, "lat" => 45.0710, "lon" => 6.4094, "ele" => 110.0 }
      ]
    )
  end

  def efforts_table(page)
    page.css("table").find do |table|
      table.at_css("caption")&.text&.strip == I18n.t("segments.efforts.title")
    end
  end

  def effort_row(table, workout)
    table.css("tbody tr").find { |row| row.at_css("a[href='#{workout_path(workout)}']") }
  end

  def game_distance_badge_in(node)
    node.css("[aria-label]").find do |element|
      element["aria-label"] == I18n.t("workouts.game_distance.badge")
    end
  end

  def expect_mixed_effort_markers(page, marked:, plain:)
    table = efforts_table(page)
    marked_row = effort_row(table, marked)
    plain_row = effort_row(table, plain)
    expect(marked_row.css("td")[4].text.strip).to eq("—")
    expect(game_distance_badge_in(marked_row)).to be_present
    expect(plain_row.css("td")[4].text).to include(I18n.t("units.speed.kmh"))
    expect(game_distance_badge_in(plain_row)).to be_nil

    phone_row = page.css(".allure-card-list > li").find { |row| row.text.include?(marked.title) }
    expect(game_distance_badge_in(phone_row)).to be_present
    secondary = phone_row.at_css(".text-secondary.small.allure-table-nums").text.squish
    expect(secondary).not_to include(I18n.t("units.speed.kmh"))
    expect(secondary).not_to match(/·\s*$/)
  end

  describe "owner access" do
    it "requires authentication" do
      get segments_path

      expect(response).to redirect_to(new_session_path)
    end

    it "lists the viewer's own segments on Mes parcours and not others' untraversed ones" do
      own = create(:segment, user:, name: "Mon col")
      create(:segment, name: "Col public", visibility: "public")
      create(:segment, name: "Col privé")
      sign_in_user

      get segments_path(tab: "mine")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Mon col")
      expect(response.body).not_to include("Col public", "Col privé")
    end

    it "redirects the legacy segment kind to Mes parcours" do
      sign_in_user

      get segments_path(kind: "segment")

      expect(response).to redirect_to(segments_path(tab: "mine"))
      expect(response).to have_http_status(:moved_permanently)
    end

    it "returns 404 for another user's segment" do
      segment = create(:segment, name: "Private course")
      sign_in_user

      get segment_path(segment)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "selection and creation" do
    it "renders the owner selection workspace" do
      add_source_points
      sign_in_user

      get new_workout_segment_path(workout)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(
        workout_track_path(workout),
        workout_segment_selection_path(workout),
        "data-controller=\"segment-selection\"",
        "segment-creation-workspace",
        "allure-map--tall",
        'name="segment[source_start_index]"',
        'name="segment[source_end_index]"',
        "aria-live=\"polite\""
      )
    end

    it "uses shared workout and segment parent links on creation and edit" do
      add_source_points
      segment = create(:segment, user:, sport:, name: "Col parent")
      sign_in_user

      get new_workout_segment_path(workout)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(I18n.t("segments.new.title"))
      expect(header.at_css(".page-pretitle")).to be_nil
      parent = header.at_css(".allure-page-header__parent")
      expect(parent["href"]).to eq(workout_path(workout))
      expect(parent.at_css("span").text).to eq(workout.title)

      get new_workout_route_path(workout)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(I18n.t("routes.new.title"))
      expect(header.at_css(".allure-page-header__parent")["href"]).to eq(workout_path(workout))
      expect(header.at_css(".page-pretitle")).to be_nil

      get edit_segment_path(segment)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(I18n.t("segments.edit.title"))
      parent = header.at_css(".allure-page-header__parent")
      expect(parent["href"]).to eq(segment_path(segment))
      expect(parent.at_css("span").text).to eq(segment.name)
      expect(header.at_css(".page-pretitle")).to be_nil
    end

    it "exposes indexed selection data only to the workout owner" do
      add_source_points
      sign_in_user

      get workout_segment_selection_path(workout)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
      expect(response.parsed_body["points"]).to include(
        hash_including("index" => 0, "segment_index" => 0)
      )
    end

    it "does not expose selection data for another user's workout" do
      other_workout = create(:workout)
      sign_in_user

      get workout_segment_selection_path(other_workout)

      expect(response).to have_http_status(:not_found)
    end

    it "creates a segment from server-reconstructed source points" do
      add_source_points
      sign_in_user

      expect do
        post workout_segments_path(workout), params: {
          segment: {
            name: "Morning climb",
            description: "The useful part",
            source_start_index: 0,
            source_end_index: 2,
            match_tolerance_meters: 25
          }
        }
      end.to change(Segment, :count).by(1)

      segment = Segment.order(:id).last
      expect(response).to redirect_to(segment_path(segment))
      expect(segment.source_workout).to eq(workout)
      expect(segment.visibility).to eq("private")
    end

    it "creates a segment with the visibility chosen at creation" do
      add_source_points
      sign_in_user

      post workout_segments_path(workout), params: {
        segment: {
          name: "Shared part",
          source_start_index: 0,
          source_end_index: 2,
          match_tolerance_meters: 25,
          visibility: "followers_only"
        }
      }

      expect(Segment.order(:id).last.visibility).to eq("followers_only")
    end

    it "requires the corridor acknowledgment to create a shared segment through a privacy zone" do
      add_source_points
      create(:privacy_zone, user:)
      sign_in_user

      expect do
        post workout_segments_path(workout), params: {
          segment: {
            name: "Zoned part",
            source_start_index: 0,
            source_end_index: 2,
            match_tolerance_meters: 25,
            visibility: "public"
          }
        }
      end.not_to change(Segment, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(I18n.t("segments.form.corridor.confirm"))
    end

    it "creates the shared segment once the corridor is acknowledged" do
      add_source_points
      create(:privacy_zone, user:)
      sign_in_user

      post workout_segments_path(workout), params: {
        segment: {
          name: "Zoned part",
          source_start_index: 0,
          source_end_index: 2,
          match_tolerance_meters: 25,
          visibility: "public",
          acknowledge_privacy_zones: "1"
        }
      }

      segment = Segment.order(:id).last
      expect(response).to redirect_to(segment_path(segment))
      expect(segment.visibility).to eq("public")
      expect(segment.privacy_zone_acknowledged_at).to be_present
    end

    it "creates an all-sports segment when the sport is blank" do
      add_source_points
      sign_in_user

      post workout_segments_path(workout), params: {
        segment: {
          name: "Tous sports",
          source_start_index: 0,
          source_end_index: 2,
          match_tolerance_meters: 25,
          sport_id: ""
        }
      }

      expect(Segment.order(:id).last.sport).to be_nil
    end

    it "creates a segment for the selected sport" do
      add_source_points
      sign_in_user
      other = create(:sport)

      post workout_segments_path(workout), params: {
        segment: {
          name: "Autre sport",
          source_start_index: 0,
          source_end_index: 2,
          match_tolerance_meters: 25,
          sport_id: other.id
        }
      }

      expect(Segment.order(:id).last.sport).to eq(other)
    end

    it "rejects an invalid selection without creating a segment" do
      add_source_points
      sign_in_user

      expect do
        post workout_segments_path(workout), params: {
          segment: { name: "No selection", source_start_index: 0, source_end_index: 0 }
        }
      end.not_to change(Segment, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("doit contenir au moins deux points")
      expect(response.body).to include('value="0" name="segment[source_start_index]"')
      expect(response.body).to include('value="0" name="segment[source_end_index]"')
    end

    it "ties a missing name message to the name field" do
      add_source_points
      sign_in_user

      post workout_segments_path(workout), params: {
        segment: { name: "", source_start_index: 0, source_end_index: 2 }
      }

      expect(response).to have_http_status(:unprocessable_content)
      field = response.parsed_body.at_css("#segment_name")
      expect(field["class"]).to include("is-invalid")
      expect(field["aria-invalid"]).to eq("true")
      expect(field["aria-describedby"]).to include("segment_name_error")
      expect(response.parsed_body.at_css("#segment_name_error").text).to eq("Nom est obligatoire")
      expect(response.parsed_body.at_css(".alert-danger").text).to include("Nom est obligatoire")
      expect(response.parsed_body.at_css(".alert-danger").text).not_to include("au moins 1 caractère")
      expect(response.parsed_body.at_css(".alert-danger a[href='#segment_name']")).to be_present
    end

    it "cannot select another user's workout" do
      other_workout = create(:workout)
      sign_in_user

      get new_workout_segment_path(other_workout)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "routes" do
    it "redirects the legacy routes kind to its type of Mes parcours" do
      sign_in_user

      get segments_path(kind: "route")

      expect(response).to redirect_to(segments_path(tab: "mine", type: "route"))
      expect(response).to have_http_status(:moved_permanently)
    end

    it "lists only the current user's routes on Mes parcours, narrowed to routes" do
      own = create(:segment, :route, user:, name: "Own route")
      create(:segment, user:, name: "Plain segment")
      create(:segment, :route, name: "Hidden route")
      sign_in_user

      get segments_path(tab: "mine", type: "route")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Own route")
      expect(response.body).not_to include("Plain segment")
      expect(response.body).not_to include("Hidden route")
    end

    it "renders the tabs as a segmented control, active on Mes parcours" do
      sign_in_user

      get segments_path(tab: "mine")
      page = Nokogiri::HTML(response.body)
      nav = page.at_css(".allure-segments-kind-switch")

      header = page.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(I18n.t("segments.index.title"))
      expect(header.at_css(".page-pretitle")).to be_nil
      actions = header.at_css(".allure-page-header__actions")
      expect(actions.css("> a").map { |link| link["href"] }).to eq([ new_segment_path, new_route_import_path ])
      expect(actions.element_children[0]["class"]).to include("btn-primary")
      expect(actions.at_css(".d-md-none").text).to eq(I18n.t("segments.index.new_button_short"))
      # Below md the import leaves the title's row for the ⋯ menu, which holds
      # nothing else and so leaves with it from md (DESIGN.md §7.4).
      expect(actions.element_children[1]["class"]).to include("btn-outline-secondary", "d-none", "d-md-inline-flex")
      menu_items = actions.css("> .allure-page-header__overflow:last-child .dropdown-menu > *")
      expect(menu_items.map { |item| [ item["href"], item["class"], item.text ] })
        .to eq([ [ new_route_import_path, "dropdown-item d-md-none", I18n.t("route_imports.index.button") ] ])
      expect(page.at_css("title").text).to start_with("#{I18n.t("segments.index.title")} · ")
      expect(nav).to be_present
      expect(nav["aria-label"]).to eq(I18n.t("segments.index.tabs.label"))
      expect(response.body).to match(/class="nav-link active"[^>]*aria-current="true"/)
      expect(response.body).not_to include("nav-tabs", "role=\"tab\"")
    end

    it "renders the route creation workspace for the owner" do
      add_source_points
      sign_in_user

      get new_workout_route_path(workout)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(workout_track_path(workout), 'name="route[name]"')
      expect(response.parsed_body.at_css("input#route_match_tolerance_meters")["value"]).to eq("100")
    end

    it "creates a whole-track route" do
      add_source_points
      sign_in_user

      expect do
        post workout_routes_path(workout), params: {
          route: { name: "Morning loop", description: "The whole thing", match_tolerance_meters: 25 }
        }
      end.to change(Segment, :count).by(1)

      route = Segment.order(:id).last
      expect(response).to redirect_to(segment_path(route))
      expect(route).to have_attributes(kind: "route", source_workout: workout, visibility: "private")
    end

    it "cannot create or view a route from another user's workout" do
      other_workout = create(:workout)
      sign_in_user

      get new_workout_route_path(other_workout)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "segment representations" do
    let!(:segment) { create(:segment, user:, sport:) }
    let!(:effort) { create(:segment_effort, segment:, workout: create(:workout, user:, sport:)) }

    before { sign_in_user }

    it "renders the owner page with efforts and the sport-preferred pace or speed column" do
      get segment_path(segment)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(segment.name, effort.workout.title, segment_efforts_path(segment))
      expect(response.body).to include(%(<th scope="col" class="text-end">#{I18n.t("segments.leaderboard.speed")}</th>))
    end

    it "uses the shared course header with regular owner actions and a confirmed last deletion" do
      get segment_path(segment)

      page = response.parsed_body
      header = page.at_css(".page-header .allure-page-header")
      expect(page.css(".page-header h1").size).to eq(1)
      expect(header.at_css(".page-pretitle")).to be_nil
      expect(header.at_css(".allure-page-header__context").text).to include(I18n.t("segments.show.pretitles.owner.segment"))
      expect(header.at_css(".allure-page-header__title > .sport-tile.avatar-md")).to be_present
      expect(header.at_css("h1.page-title").text).to eq(segment.name)
      expect(header.at_css(".allure-page-header__metadata .allure-segment-sport").text).to include(sport.label)
      expect(header.at_css(".allure-page-header__metadata .sport-tile")).to be_nil
      expect(header.at_css(".allure-page-header__badges")).to be_nil
      expect(header.css(".btn-sm")).to be_empty

      layout = page.at_css(".allure-detail-layout--segment")
      expect(layout.element_children.map { |child| child["class"] }).to eq(
        %w[allure-detail-before-map allure-detail-map allure-detail-after-map]
      )
      expect(layout.at_css(".allure-detail-content")).to be_nil

      actions = header.at_css(".allure-page-header__actions")
      expect(actions.element_children.size).to eq(3)
      expect(actions.element_children[0]["href"]).to eq(edit_segment_path(segment))
      expect(actions.element_children[0]["class"]).to include("btn-outline-secondary", "d-none", "d-md-inline-flex")
      expect(actions.element_children[1].at_css("button.allure-favorite-button")["class"]).to include("btn-outline-secondary")
      expect(actions.element_children[2]["class"]).to include("allure-page-header__overflow")
      expect(header.css("button.allure-favorite-button").size).to eq(1)

      menu = header.at_css(".allure-page-header__overflow .dropdown-menu")
      expect(menu.element_children.first["href"]).to eq(edit_segment_path(segment))
      expect(menu.css("form[action='#{segment_favorite_path(segment)}']")).to be_empty
      deletion = menu.element_children.last
      expect(menu.at_css("form[action='#{segment_path(segment)}']")).to be_present
      expect(deletion["action"]).to eq(segment_path(segment))
      expect(deletion["data-confirm-title"]).to eq(I18n.t("segments.show.confirm.title"))
      expect(deletion.at_css("button")["class"]).to include("dropdown-item", "text-danger")
    end

    it "renders the detail card as summary tiles without a ranking on a private course" do
      get segment_path(segment)

      expect(response.body).to include("allure-primary-metrics", "allure-secondary-metrics")
      expect(response.body).to include(
        I18n.t("segments.details.distance"), I18n.t("segments.details.ascent"),
        I18n.t("segments.details.efforts"), I18n.t("segments.details.participants")
      )
      expect(response.body).not_to include(I18n.t("segments.details.ranking"))
    end

    it "renders the stored elevation profile chart and its table equivalent" do
      segment.update!(elevation_profile: [
        { "d" => 0.0, "ele" => 100.0 },
        { "d" => 250.0, "ele" => 112.0 }
      ])

      get segment_path(segment)

      expect(response.body).to include(segment_chart_path(segment))
      expect(response.body).to include(I18n.t("segments.show.chart.title"))
      expect(response.body).to include(I18n.t("segments.show.chart.data"))
    end

    it "shows the unavailable state without requesting a chart when no profile exists" do
      get segment_path(segment)

      expect(response.body).not_to include(segment_chart_path(segment))
      expect(response.body).to include(ERB::Util.html_escape(I18n.t("segments.show.chart.unavailable")))
    end

    it "returns the private segment geometry" do
      get segment_track_path(segment)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/geo+json")
      expect(response.headers["Cache-Control"]).to eq("private, no-store")

      body = JSON.parse(response.body)
      expect(body).to include("type" => "FeatureCollection")
      expect(body.dig("features", 0, "geometry", "type")).to eq("LineString")
      expect(body.dig("features", 0, "geometry", "coordinates"))
        .to eq([ [ 6.4074, 45.071 ], [ 6.4092, 45.0728 ] ])
    end

    it "sends the cumulative distances hover sync needs, with no per-point metrics" do
      get segment_track_path(segment)

      properties = JSON.parse(response.body).dig("features", 0, "properties")
      expect(properties["segment_index"]).to eq(0)
      expect(properties["distance"]).to eq([ 0.0, 250.0 ])
      expect(properties.keys).to contain_exactly("segment_index", "distance")
    end

    it "renders the owner effort history and never another athlete's effort" do
      own_workout = effort.workout
      own_workout.update!(title: "Ma sortie")
      other_workout = create(:workout, user: create(:user), sport:, title: "Sortie d'un autre")

      create(:segment_effort, segment:, workout: other_workout, user: other_workout.user, sport:)

      get segment_path(segment)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(own_workout.title, segment_efforts_path(segment))
      expect(response.body).not_to include(other_workout.title)

      get segment_efforts_path(segment)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(own_workout.title)
      expect(response.body).not_to include(other_workout.title)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(I18n.t("segments.efforts.pretitle"))
      expect(header.at_css(".page-pretitle, .btn-outline-secondary")).to be_nil
      parent = header.at_css(".allure-page-header__parent")
      expect(parent["href"]).to eq(segment_path(segment))
      expect(parent.at_css("span").text).to eq(segment.name)
      expect(response.parsed_body.at_css("title").text)
        .to start_with("#{I18n.t("segments.efforts.pretitle")} · #{segment.name} · ")
    end

    it "draws no progression chart for a single effort" do
      get segment_path(segment)

      expect(response.body).not_to include('data-controller="segment-progress-chart"')
    end

    it "renders the viewer's own progression, oldest first, without another athlete's effort" do
      effort.update!(started_at: 2.months.ago, elapsed_time: 300)
      later = create(:workout, user:, sport:, title: "Sortie record")
      create(:segment_effort, segment:, workout: later, started_at: 1.month.ago, elapsed_time: 280)
      other_workout = create(:workout, user: create(:user), sport:, title: "Sortie d'un autre")
      create(:segment_effort, segment:, workout: other_workout, user: other_workout.user, sport:, elapsed_time: 200)

      get segment_path(segment)

      expect(response.body).to include('data-controller="segment-progress-chart"', I18n.t("segments.progress.title"))
      payload = JSON.parse(Nokogiri::HTML(response.body)
        .at_css("[data-segment-progress-chart-payload-value]")["data-segment-progress-chart-payload-value"])
      points = payload["points"]
      expect(points.pluck("y")).to eq([ 300, 280 ])
      expect(points.pluck("place")).to eq([ 2, 1 ])
      expect(points.first["gap"]).to eq("#{I18n.t('segments.progress.places.second')} · #{I18n.t('segments.progress.gap', time: '0:20')}")
      expect(points.last).to include("title" => "Sortie record", "url" => workout_path(later), "gap" => I18n.t("segments.progress.record"))
      expect(payload["trend"]).to eq([])
      expect(response.body).not_to include(other_workout.title)
      expect(response.body).to include(ERB::Util.html_escape(I18n.t("segments.progress.gap", time: "0:20")))
    end

    it "keeps an excluded workout's effort out of the progression it feeds" do
      effort.update!(started_at: 2.months.ago, elapsed_time: 300)
      later = create(:workout, user:, sport:, title: "Sortie éligible")
      create(:segment_effort, segment:, workout: later, started_at: 1.week.ago, elapsed_time: 280)
      excluded = create(:workout, user:, sport:, title: "Sortie hors records", records_excluded: true)
      create(:segment_effort, segment:, workout: excluded, started_at: 1.month.ago, elapsed_time: 250)

      get segment_path(segment)

      expect(response.body).to include(excluded.title)
      payload = JSON.parse(Nokogiri::HTML(response.body)
        .at_css("[data-segment-progress-chart-payload-value]")["data-segment-progress-chart-payload-value"])
      expect(payload["points"].pluck("y")).to eq([ 300, 280 ])
      expect(payload["points"].pluck("place")).to eq([ 2, 1 ])
    end

    it "keeps a game-distance workout's effort out of the progression it feeds" do
      virtual = catalog_sport("cycling_virtual")
      virtual_segment = create(:segment, user:, sport: virtual)
      first = create(:workout, user:, sport: virtual, title: "Eligible first")
      later = create(:workout, user:, sport: virtual, title: "Eligible later")
      marked = create(:workout, user:, sport: virtual, title: "Game distance", game_distance: true)
      create(:segment_effort, segment: virtual_segment, workout: first, started_at: 2.months.ago, elapsed_time: 300)
      create(:segment_effort, segment: virtual_segment, workout: later, started_at: 1.week.ago, elapsed_time: 280)
      create(:segment_effort, segment: virtual_segment, workout: marked, started_at: 1.month.ago, elapsed_time: 250)

      get segment_path(virtual_segment)

      payload = JSON.parse(response.parsed_body
        .at_css("[data-segment-progress-chart-payload-value]")["data-segment-progress-chart-payload-value"])
      expect(payload["points"].pluck("y")).to eq([ 300, 280 ])
      expect(payload["points"].pluck("title")).not_to include(marked.title)
    end

    it "dashes and badges game-distance efforts while keeping the other effort's speed" do
      virtual = catalog_sport("cycling_virtual")
      virtual_segment = create(:segment, user:, sport: virtual)
      marked = create(:workout, user:, sport: virtual, title: "Marked effort", game_distance: true)
      plain = create(:workout, user:, sport: virtual, title: "Plain effort")
      create(:segment_effort, segment: virtual_segment, workout: marked, average_speed: 4.0)
      create(:segment_effort, segment: virtual_segment, workout: plain, average_speed: 5.0)

      get segment_path(virtual_segment)
      expect_mixed_effort_markers(response.parsed_body, marked:, plain:)

      get segment_efforts_path(virtual_segment)
      expect_mixed_effort_markers(response.parsed_body, marked:, plain:)
    end

    it "drops the pace or speed column when every effort is game-distance" do
      virtual = catalog_sport("cycling_virtual")
      virtual_segment = create(:segment, user:, sport: virtual)
      first = create(:workout, user:, sport: virtual, title: "Marked first", game_distance: true)
      second = create(:workout, user:, sport: virtual, title: "Marked second", game_distance: true)
      create(:segment_effort, segment: virtual_segment, workout: first)
      create(:segment_effort, segment: virtual_segment, workout: second)

      [ segment_path(virtual_segment), segment_efforts_path(virtual_segment) ].each do |path|
        get path
        table = efforts_table(response.parsed_body)
        expect(table.css("thead th").size).to eq(5)
        expect(table.css("thead th").map(&:text)).not_to include(I18n.t("segments.leaderboard.speed"))
        expect(table.css("tbody tr").map { |row| row.css("td").size }).to all(eq(5))
      end
    end

    it "sends the trend once the viewer has three outings" do
      now = Time.current.change(usec: 0)
      effort.update!(started_at: now - 90.days, elapsed_time: 300)
      [ [ now - 60.days, 290 ], [ now - 30.days, 280 ] ].each do |started_at, elapsed_time|
        create(:segment_effort, segment:, workout: create(:workout, user:, sport:), started_at:, elapsed_time:)
      end

      get segment_path(segment)

      payload = JSON.parse(Nokogiri::HTML(response.body)
        .at_css("[data-segment-progress-chart-payload-value]")["data-segment-progress-chart-payload-value"])
      # Under five outings the whole trend is the dotted series.
      expect(payload["trend"]).to eq([])
      expect(payload["trend_uncertain"].pluck("y").values_at(0, -1)).to eq([ 300.0, 280.0 ])
      expect(payload["trend_uncertain"].pluck("x").each_cons(2)).to all(satisfy { |a, b| a < b })
    end

    it "draws one progression chart per sport holding two efforts" do
      effort.update!(started_at: 3.months.ago, elapsed_time: 300)
      create(:segment_effort, segment:, workout: create(:workout, user:, sport:), started_at: 2.months.ago, elapsed_time: 290)
      walking = catalog_sport("walking")
      2.times do |index|
        create(:segment_effort, segment:, workout: create(:workout, user:, sport: walking), sport: walking,
                                started_at: (index + 1).weeks.ago, elapsed_time: 900 + index)
      end
      cycling = catalog_sport("cycling")
      create(:segment_effort, segment:, workout: create(:workout, user:, sport: cycling), sport: cycling, elapsed_time: 120)

      get segment_path(segment)

      charts = Nokogiri::HTML(response.body).css('[data-controller="segment-progress-chart"]')
      expect(charts.size).to eq(2)
      expect(charts.map { JSON.parse(it["data-segment-progress-chart-payload-value"])["points"].size }).to eq([ 2, 2 ])
      expect(response.body).to include(ERB::Util.html_escape(I18n.t("segments.progress.sport_title", sport: walking.translated_name)))
    end

    it "deletes efforts and schedules a backfill when matching settings change" do
      expect do
        patch segment_path(segment), params: { segment: { match_tolerance_meters: 30 } }
      end.to change(SegmentEffort, :count).by(-1)
        .and(change { enqueued_jobs.count }.by(1))

      expect(response).to redirect_to(segment_path(segment))
      expect(segment.reload.match_tolerance_meters).to eq(30)
    end

    it "rebuilds efforts and schedules a backfill when the sport changes" do
      other = create(:sport)

      expect do
        patch segment_path(segment), params: { segment: { sport_id: other.id } }
      end.to change(SegmentEffort, :count).by(-1)
        .and have_enqueued_job(Segments::BackfillSegmentJob)

      expect(response).to redirect_to(segment_path(segment))
      expect(segment.reload.sport).to eq(other)
    end

    it "shares the segment and schedules a backfill for other users' workouts" do
      # A share enqueues a backfill for other users' past workouts and must not
      # delete the existing efforts; eligibility follows on read.
      expect do
        patch segment_path(segment), params: { segment: { visibility: "public" } }
      end.to have_enqueued_job(Segments::BackfillSegmentJob)

      expect(response).to redirect_to(segment_path(segment))
      expect(segment.reload).to have_attributes(visibility: "public")
      expect(SegmentEffort.where(segment:).count).to eq(1)
    end
  end

  describe "shared course visibility" do
    let(:owner) { create(:user) }
    let(:viewer) { create(:user) }
    let!(:source) { create(:workout, user: owner, sport:, title: "Secret source workout") }
    let!(:segment) { create(:segment, user: owner, sport:, source_workout: source) }

    def sign_in_viewer
      post session_path, params: { email_address: viewer.email_address, password: "allure-test-password" }
    end

    it "404s another user while private" do
      sign_in_viewer

      get segment_path(segment)
      expect(response).to have_http_status(:not_found)

      get segment_track_path(segment)
      expect(response).to have_http_status(:not_found)
    end

    it "redirects an anonymous visitor to sign-in while private" do
      get segment_path(segment)
      expect(response).to redirect_to(new_session_path)

      get segment_track_path(segment)
      expect(response).to redirect_to(new_session_path)
    end

    context "when public" do
      before { segment.update!(visibility: "public") }

      it "renders the course to a signed-in non-owner without owner-only blocks" do
        sign_in_viewer
        get segment_path(segment)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(segment.name)
        expect(response.body).to include(segment_track_path(segment))
        expect(response.body).to include(I18n.t("segments.details.descent"), I18n.t("segments.details.participants"))
        expect(response.body).not_to include("Secret source workout")
        expect(response.body).not_to include(edit_segment_path(segment))
        # The form, not its word: release notes sit in every page and may use it.
        expect(response.parsed_body.at_css("form[action='#{segment_path(segment)}']")).to be_nil
      end

      it "uses the shared header with creator metadata and regular non-owner actions" do
        sign_in_viewer
        get segment_path(segment)

        header = response.parsed_body.at_css(".page-header .allure-page-header")
        expect(header.at_css(".allure-page-header__context").text).to include(I18n.t("segments.show.pretitles.shared.segment"))
        expect(header.at_css(".allure-page-header__title > .sport-tile.avatar-md")).to be_present
        expect(header.at_css(".allure-page-header__metadata .allure-segment-creator").text)
          .to include(owner.display_name, "@#{owner.username}")
        expect(header.at_css(".allure-page-header__badges")).to be_nil
        expect(header.css(".btn-sm")).to be_empty
        favorite = header.at_css(".allure-page-header__actions button.allure-favorite-button")
        expect(favorite["class"]).to include("btn-outline-secondary")
        expect(header.at_css(".allure-page-header__actions > .allure-page-header__overflow")).to be_present
        expect(header.at_css("a[href='#{edit_segment_path(segment)}']")).to be_nil
        menu = header.at_css(".allure-page-header__overflow .dropdown-menu")
        expect(menu.css("form[action='#{segment_copy_path(segment)}']").size).to eq(2)
      end

      it "counts only the participants the viewer sees ranked, never an unpublished effort" do
        athlete = create(:user)
        workout = create(:workout, user: athlete, sport:)
        create(:segment_effort, segment:, workout:, user: athlete, sport:)
        participants = %r{<dt>#{I18n.t("segments.details.participants")}</dt>\s*<dd>(\d+)</dd>}

        sign_in_viewer
        get segment_path(segment)
        expect(response.body[participants, 1]).to eq("0")

        profile = build(:publishing_profile, user: athlete)
        profile.settings = profile.settings.merge("route" => true)
        create(:workout_publication, workout:, publishing_profile: profile, status: "active")

        get segment_path(segment)
        expect(response.body[participants, 1]).to eq("1")
      end

      it "serves the geometry to a signed-in non-owner" do
        sign_in_viewer
        get segment_track_path(segment)

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("application/geo+json")
      end

      it "hides the owner's effort history from a signed-in non-owner" do
        create(:segment_effort, segment:, workout: create(:workout, user: owner, sport:, title: "Owner private effort"))
        sign_in_viewer

        get segment_path(segment)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("Secret source workout")
        expect(response.body).not_to include("Owner private effort")
        expect(response.body).not_to include(I18n.t("segments.show.edit"))
      end

      it "shows the all-sports label for a multi-sport course" do
        segment.update!(sport: nil)
        sign_in_viewer

        get segment_path(segment)

        expect(response.body).to include(I18n.t("segments.details.all_sports"))
      end
    end

    context "when followers_only" do
      before do
        segment.update!(visibility: "followers_only")
        create(:local_actor, user: owner)
        create(:local_actor, user: viewer)
      end

      it "404s a signed-in non-follower and redirects an anonymous visitor" do
        sign_in_viewer

        get segment_path(segment)
        expect(response).to have_http_status(:not_found)

        get segment_track_path(segment)
        expect(response).to have_http_status(:not_found)

        delete session_path
        get segment_path(segment)
        expect(response).to redirect_to(new_session_path)
      end

      it "allows an accepted local follower" do
        create(:following, :accepted, follower_actor: viewer.actor, followed_actor: owner.actor)
        sign_in_viewer

        get segment_path(segment)
        expect(response).to have_http_status(:ok)

        get segment_track_path(segment)
        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "sharing through a privacy zone" do
    let!(:segment) { create(:segment, user:, sport:) }

    it "requires an acknowledgment before sharing an intersecting corridor" do
      create(:privacy_zone, user:)
      sign_in_user

      patch segment_path(segment), params: { segment: { visibility: "public" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(I18n.t("segments.form.corridor.confirm"))
      expect(segment.reload).to have_attributes(visibility: "private", privacy_zone_acknowledged_at: nil)
    end

    it "shares the corridor once the owner acknowledges" do
      create(:privacy_zone, user:)
      sign_in_user

      patch segment_path(segment), params: { segment: { visibility: "public", acknowledge_privacy_zones: "1" } }

      expect(response).to redirect_to(segment_path(segment))
      expect(segment.reload.visibility).to eq("public")
      expect(segment.reload.privacy_zone_acknowledged_at).to be_present
    end

    it "rolls a failed tolerance update back completely" do
      create(:privacy_zone, user:)
      segment.update_columns(visibility: "public", privacy_zone_acknowledged_at: Time.current)
      effort = create(:segment_effort, segment:, workout: create(:workout, user:, sport:))
      sign_in_user

      patch segment_path(segment), params: { segment: { match_tolerance_meters: 30 } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(segment.reload.match_tolerance_meters).to eq(25)
      expect(SegmentEffort.exists?(effort.id)).to be(true)
    end
  end
end
