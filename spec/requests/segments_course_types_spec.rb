# frozen_string_literal: true

require "rails_helper"

# Mes parcours holds every kind of course (docs/dev/SEGMENTS.md §7.1): the
# viewer's segments, routes and loops, and the ones they ran. The type filter
# narrows it to one kind, and the former itineraries page now lands here.
RSpec.describe "Course types on Mes parcours" do
  let(:viewer) { create(:user) }
  let(:sport) { create(:sport) }

  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "allure-test-password" }
  end

  def page
    Nokogiri::HTML(response.body)
  end

  def row_names
    page.css("table.allure-segment-table tbody tr .allure-table-title a").map(&:text)
  end

  before { sign_in(viewer) }

  describe "the list" do
    before do
      create(:segment, user: viewer, sport:, name: "Un segment")
      create(:segment, :route, user: viewer, sport:, name: "Le grand tour")
      create(:segment, :loop, user: viewer, sport:, name: "La piste")
      create(:segment, :route, name: "Route d'un autre")
    end

    it "lists the viewer's segments, routes and loops together and nobody else's" do
      get segments_path(tab: "mine")

      expect(row_names).to contain_exactly("Un segment", "Le grand tour", "La piste")
      expect(response.body).not_to include("Route d'un autre")
    end

    it "names the kind of a route and a loop, never of a plain segment" do
      get segments_path(tab: "mine")

      badges = page.css("tbody tr").to_h do |row|
        [ row.at_css(".allure-table-title a").text, row.css("[data-badge='kind']").map { it.text.strip } ]
      end
      expect(badges["Le grand tour"]).to eq([ I18n.t("catalogs.kinds.route") ])
      expect(badges["La piste"]).to eq([ I18n.t("catalogs.kinds.loop") ])
      expect(badges["Un segment"]).to be_empty
    end

    it "narrows to one kind with `type`" do
      get segments_path(tab: "mine", type: "route")
      expect(row_names).to eq([ "Le grand tour" ])

      get segments_path(tab: "mine", type: "loop")
      expect(row_names).to eq([ "La piste" ])

      get segments_path(tab: "mine", type: "segment")
      expect(row_names).to eq([ "Un segment" ])
    end

    it "reads an unknown type as every kind" do
      get segments_path(tab: "mine", type: "bogus")

      expect(row_names.size).to eq(3)
    end

    it "offers the type choice in the drawer, with the kinds the list holds" do
      get segments_path(tab: "mine")

      drawer = page.at_css("#course-filters")
      select = drawer.at_css("select[name='type']")
      expect(drawer.at_css("label[for='type']").text).to eq(I18n.t("segments.index.types.label"))
      expect(select.css("option").map { it["value"] }).to eq([ "", "segment", "route", "loop" ])
      expect(page.css(".allure-filter-bar__controls select[name='type']")).to be_empty
    end

    it "counts the active drawer filters on the toggle and shows them as removable chips" do
      get segments_path(tab: "mine")
      toggle = page.at_css("button.filter-toggle[aria-controls='course-filters']")
      expect(toggle.at_css(".badge")).to be_nil

      get segments_path(tab: "mine", type: "route")
      toggle = page.at_css("button.filter-toggle[aria-controls='course-filters']")
      expect(toggle.at_css(".badge").text).to eq("1")
      chip = page.at_css(".allure-filter-bar .badge.bg-primary-lt")
      expect(chip.text.strip).to eq(I18n.t("segments.index.types.route"))
      expect(chip.at_css("a")["href"]).to eq(segments_path(tab: "mine"))
      expect(chip.at_css("a")["aria-label"]).to eq(I18n.t("segments.index.filters.remove_filter", filter: I18n.t("segments.index.types.route")))
    end

    it "shrinks the sort to its icon beside the drawer toggle" do
      get segments_path(tab: "mine")

      expect(page.at_css(".allure-filter-bar__select--compact select[name='sort']")).to be_present
    end

    it "keeps the type across a sort header and offers the way back to every kind" do
      get segments_path(tab: "mine", type: "route")

      hrefs = page.css("th.allure-sort-cell a").map { it["href"] }
      expect(hrefs).to include(segments_path(tab: "mine", type: "route", sort: "name_asc"))
      expect(page.at_css("a[href='#{segments_path(tab: "mine")}']", text: I18n.t("segments.index.filters.clear"))).to be_present
    end

    it "states a filtered-empty list instead of the never-populated one" do
      viewer.segments.where(kind: "loop").destroy_all

      get segments_path(tab: "mine", type: "loop")

      expect(page.at_css(".empty-title").text).to eq(I18n.t("segments.index.filtered_empty.title"))
    end
  end

  it "leaves the type choice and the drawer out when one kind alone is present" do
    create(:segment, user: viewer, sport:)

    get segments_path(tab: "mine")

    expect(page.at_css("select[name='type']")).to be_nil
    expect(page.at_css("#course-filters")).to be_nil
    expect(page.at_css("button.filter-toggle")).to be_nil
    # Alone, the sort keeps the whole row.
    expect(page.at_css(".allure-filter-bar__select--compact")).to be_nil
  end

  it "offers the origin in the drawer of Mes parcours when a catalog holds a course the viewer ran" do
    catalog = create(:course_catalog, name: "Cols du club")
    course = create(:catalog_course, catalog:, sport:, name: "Col du catalogue")
    workout = create(:workout, user: viewer, sport:)
    create(:segment_effort, segment: course, workout:, user: viewer, sport:, elapsed_time: 100, moving_time: 95)
    create(:segment, user: viewer, sport:, name: "Mon col")

    get segments_path(tab: "mine")
    origin = page.at_css("#course-filters select[name='origin']")
    expect(origin.css("option").map { it["value"] }).to eq([ "", Segments::ListQuery::CREATED_FILTER, catalog.key ])

    get segments_path(tab: "mine", origin: catalog.key)
    expect(row_names).to eq([ "Col du catalogue" ])
    expect(page.at_css("button.filter-toggle .badge").text).to eq("1")
    expect(page.at_css(".allure-filter-bar .badge.bg-primary-lt").text.strip).to eq("Cols du club")
  end

  it "keeps the drawer off Favoris while one kind alone is starred" do
    segment = create(:segment, user: viewer, sport:)
    create(:segment_favorite, segment:, user: viewer)

    get segments_path(tab: "favorites")

    expect(page.at_css("#course-filters")).to be_nil
  end

  it "counts the sports of the chosen type only" do
    other = create(:sport)
    create(:segment, user: viewer, sport: other, name: "Seul segment")
    create(:segment, :route, user: viewer, sport:, name: "Route A")
    create(:segment, :route, user: viewer, sport:, name: "Route B")

    get segments_path(tab: "mine", type: "route")

    pills = page.css(".allure-sport-filter label")
    # One sport left under the route filter: no sport pills at all.
    expect(pills).to be_empty
    expect(row_names).to contain_exactly("Route A", "Route B")
  end

  it "sorts by the date of the viewer's own latest effort by default" do
    route = create(:segment, :route, user: viewer, sport:, name: "Première")
    other_route = create(:segment, :route, user: viewer, sport:, name: "Deuxième")
    workout = create(:workout, user: viewer, sport:, started_at: 3.weeks.ago)
    create(:segment_effort, segment: route, workout:, user: viewer, sport:, elapsed_time: 100, moving_time: 95)
    later_workout = create(:workout, user: viewer, sport:, started_at: 2.weeks.ago)
    create(:segment_effort, segment: other_route, workout: later_workout, user: viewer, sport:,
                            elapsed_time: 110, moving_time: 105)

    get segments_path(tab: "mine")

    expect(row_names).to eq([ "Deuxième", "Première" ])
  end

  describe "the creation action" do
    def header_links
      page.css(".page-header a").map { it["href"] }
    end

    it "puts primary creation before secondary import on Mes parcours alone" do
      get segments_path(tab: "mine")
      # The import appears twice: its button from md, its ⋯ menu item below.
      expect(header_links).to eq([ new_segment_path, new_route_import_path, new_route_import_path ])
      actions = page.at_css(".allure-page-header__actions")
      expect(actions.element_children[0]["class"]).to include("btn-primary")
      expect(actions.element_children[1]["class"]).to include("btn-outline-secondary", "d-md-inline-flex")
      expect(actions.at_css(".allure-page-header__overflow a")["class"]).to eq("dropdown-item d-md-none")

      [ segments_path, segments_path(tab: "favorites"), segments_path(tab: "catalogs") ].each do |path|
        get path
        expect(header_links).to be_empty
        expect(page.at_css(".allure-page-header__actions")).to be_nil
      end
    end

    it "no longer links to a page of itineraries" do
      get segments_path(tab: "mine")

      expect(page.css("a[href^='/routes']")).to be_empty
    end
  end

  describe "the former addresses" do
    it "sends the itineraries page to its type of Mes parcours" do
      get "/routes"
      expect(response).to redirect_to(segments_path(tab: "mine"))
      expect(response).to have_http_status(:moved_permanently)

      get "/routes", params: { kind: "loop" }
      expect(response).to redirect_to(segments_path(tab: "mine", type: "loop"))
    end

    it "drops an unknown kind of the former page" do
      get "/routes", params: { kind: "bogus" }

      expect(response).to redirect_to(segments_path(tab: "mine"))
    end

    it "sends the legacy route and loop kinds of the index straight to their type" do
      get segments_path(kind: "route")
      expect(response).to redirect_to(segments_path(tab: "mine", type: "route"))
      expect(response).to have_http_status(:moved_permanently)

      get segments_path(kind: "loop")
      expect(response).to redirect_to(segments_path(tab: "mine", type: "loop"))
    end

    it "does not loop on the type filter's own value" do
      create(:segment, user: viewer, sport:)

      get segments_path(tab: "mine", type: "segment")

      expect(response).to have_http_status(:ok)
    end
  end
end
