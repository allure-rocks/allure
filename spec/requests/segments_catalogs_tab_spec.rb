# frozen_string_literal: true

require "rails_helper"

# The Catalogues tab and a catalog's own page (docs/dev/CATALOGS.md §9): the
# cards grouped relevant → others, each opening one catalog, whose page holds
# its segments, routes and loops apart and keeps every filter inside it.
RSpec.describe "Catalogs tab" do
  let(:viewer) { create(:user) }
  let(:sport) { create(:sport) }
  let(:home) { RGeo::Geographic.spherical_factory(srid: 4326).point(6.4074, 45.0710) }
  let(:factory) { RGeo::Geographic.spherical_factory(srid: 4326) }
  let(:catalog) { create(:course_catalog, name: "Cols du club", attribution: "Club data") }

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

  describe "cards" do
    it "leads with the catalogs that concern the viewer, folded others behind" do
      create(:catalog_course, catalog:, sport:)
      create(:workout, user: viewer, sport:, start_point: home)
      far = factory.point(2.35, 48.85)
      other = create(:course_catalog, name: "Cols lointains")
      create(:catalog_course, catalog: other, sport:,
                              geom: factory.line_string([ far, factory.point(2.3515, 48.856) ]),
                              start_point: far,
                              end_point: factory.point(2.3515, 48.856),
                              bounds: [ 48.85, 2.35, 48.856, 2.3515 ])

      get segments_path(tab: "catalogs")
      summaries = page.css("details summary").map { |node| node.text.strip }

      expect(page.text).to include("Cols du club", "Cols lointains", I18n.t("segments.catalogs.groups.relevant"))
      expect(summaries).to include(I18n.t("segments.catalogs.groups.others"))
    end

    it "lists the others flat when no catalog concerns the viewer" do
      create(:catalog_course, catalog:, sport:)

      get segments_path(tab: "catalogs")

      expect(page.css("details")).to be_empty
      expect(page.text).to include("Cols du club")
    end

    it "counts the segments, the routes and the loops apart" do
      create(:catalog_course, catalog:, sport:)
      create(:catalog_course, :route, catalog:, sport:)
      create(:catalog_course, :route, catalog:, sport:)
      create(:catalog_course, :loop, catalog:, sport:)

      get segments_path(tab: "catalogs")

      expect(page.text).to include(I18n.t("segments.catalogs.card.segments", count: 1),
                                   I18n.t("segments.catalogs.card.routes", count: 2),
                                   I18n.t("segments.catalogs.card.loops", count: 1))
    end

    it "opens the catalog through one link, its name" do
      create(:catalog_course, catalog:, sport:)
      create(:catalog_course, :route, catalog:, sport:)

      get segments_path(tab: "catalogs")

      links = page.css("main a[href^='/segments/catalogs']")
      expect(links.map { it["href"] }).to eq([ segments_catalog_path(catalog.key) ])
      expect(links.first.text).to eq("Cols du club")
    end
  end

  describe "one catalog's page" do
    before do
      create(:catalog_course, catalog:, sport:, name: "Col du catalogue")
      create(:catalog_course, :route, catalog:, sport:, name: "Tour du catalogue")
      create(:segment, user: viewer, sport:, name: "Mon col")
    end

    it "shows the segments by default and nothing of the members'" do
      get segments_catalog_path(catalog.key)

      expect(response).to have_http_status(:ok)
      expect(row_names).to eq([ "Col du catalogue" ])
      expect(response.body).not_to include("Tour du catalogue", "Mon col")
    end

    it "shows the routes on `type=route`" do
      get segments_catalog_path(catalog.key, type: "route")

      expect(row_names).to eq([ "Tour du catalogue" ])
    end

    it "shows the loops on `type=loop`" do
      create(:catalog_course, :loop, catalog:, sport:, name: "Boucle du catalogue")

      get segments_catalog_path(catalog.key, type: "loop")

      expect(row_names).to eq([ "Boucle du catalogue" ])
    end

    it "falls back to the default kind on an unknown type or one the catalog lacks" do
      get segments_catalog_path(catalog.key, type: "bogus")
      expect(row_names).to eq([ "Col du catalogue" ])

      get segments_catalog_path(catalog.key, type: "loop")
      expect(row_names).to eq([ "Col du catalogue" ])
    end

    it "names the catalog and its attribution, with a shared parent link above the title" do
      get segments_catalog_path(catalog.key)

      header = page.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq("Cols du club")
      expect(header.at_css(".allure-page-header__metadata").text).to include("Club data")
      expect(header.at_css(".page-pretitle")).to be_nil
      parent = header.at_css(".allure-page-header__parent")
      expect(parent["href"]).to eq(segments_path(tab: "catalogs"))
      expect(parent.at_css("span").text).to eq(I18n.t("segments.index.catalog_list_back"))
      expect(page.at_css("title").text).to start_with("Cols du club · #{I18n.t("segments.index.catalog_list_back")} · ")
    end

    it "steps the general tabs and the creation action aside" do
      get segments_catalog_path(catalog.key)

      expect(page.at_css("nav[aria-label='#{I18n.t("segments.index.tabs.label")}']")).to be_nil
      expect(page.css(".page-header a").map { it["href"] }).to eq([ segments_path(tab: "catalogs") ])
    end

    it "switches between the kinds it holds, with their counts" do
      create(:catalog_course, :route, catalog:, sport:)
      create(:catalog_course, :loop, catalog:, sport:)

      get segments_catalog_path(catalog.key)

      nav = page.at_css("nav[aria-label='#{I18n.t("segments.index.types.label")}']")
      expect(nav.css("a").map { it.text.squish }).to eq([ "Segments 1", "Itinéraires 2", "Boucles 1" ])
      expect(nav.at_css("a[href='#{segments_catalog_path(catalog.key, type: "route")}']")).to be_present
      expect(nav.at_css("a[href='#{segments_catalog_path(catalog.key)}']")["aria-current"]).to eq("true")
    end

    it "lists only the kinds the catalog holds" do
      create(:catalog_course, :loop, catalog:, sport:)
      catalog.segments.where(kind: "route").destroy_all

      get segments_catalog_path(catalog.key)

      nav = page.at_css("nav[aria-label='#{I18n.t("segments.index.types.label")}']")
      expect(nav.css("a").map { it.text.squish }).to eq([ "Segments 1", "Boucles 1" ])
    end

    it "hides the switch when the catalog holds a single kind" do
      catalog.segments.where(kind: "route").destroy_all

      get segments_catalog_path(catalog.key)

      expect(page.at_css("nav[aria-label='#{I18n.t("segments.index.types.label")}']")).to be_nil
    end

    it "opens a routes-only catalog on its routes" do
      catalog.segments.where(kind: "segment").destroy_all

      get segments_catalog_path(catalog.key)

      expect(row_names).to eq([ "Tour du catalogue" ])
    end

    it "never lists an inactive course" do
      create(:catalog_course, catalog:, sport:, name: "Col remplacé", active: false)

      get segments_catalog_path(catalog.key)

      expect(response.body).not_to include("Col remplacé")
    end

    it "states an empty catalog" do
      empty = create(:course_catalog, name: "Catalogue vide")

      get segments_catalog_path(empty.key)

      expect(response).to have_http_status(:ok)
      expect(page.at_css(".empty-title").text).to eq(I18n.t("segments.catalogs.course_list_empty_title"))
    end

    it "answers 404 for a disabled catalog or an unknown key" do
      disabled = create(:course_catalog, active: false)
      create(:catalog_course, catalog: disabled)

      get segments_catalog_path(disabled.key)
      expect(response).to have_http_status(:not_found)

      get segments_catalog_path("nope")
      expect(response).to have_http_status(:not_found)
    end

    it "requires an account" do
      delete session_path

      get segments_catalog_path(catalog.key)

      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "filters inside a catalog" do
    let(:other_sport) { create(:sport) }

    before do
      create(:catalog_course, :route, catalog:, sport:, name: "Tour A")
      create(:catalog_course, :route, catalog:, sport: other_sport, name: "Tour B")
      create(:catalog_course, catalog:, sport:, name: "Col A")
    end

    it "posts the toolbar to the catalog's own address, never to the tabs" do
      get segments_catalog_path(catalog.key, type: "route")

      form = page.at_css(".allure-filter-bar form")
      expect(form["action"]).to eq(segments_catalog_path(catalog.key))
      expect(form.at_css("input[name='type']")["value"]).to eq("route")
      expect(form.at_css("input[name='tab']")).to be_nil
      expect(form.at_css("input[name='origin']")).to be_nil
      expect(form.at_css("select[name='type']")).to be_nil
    end

    it "keeps the catalog across a sport filter and a sort" do
      get segments_catalog_path(catalog.key, type: "route", sports: [ sport.id ], sort: "name_asc")

      expect(response).to have_http_status(:ok)
      expect(row_names).to eq([ "Tour A" ])
      expect(page.at_css(".page-header h1").text).to eq("Cols du club")
    end

    it "keeps the catalog in the sort headers" do
      get segments_catalog_path(catalog.key, type: "route")

      hrefs = page.css("th.allure-sort-cell a").map { it["href"] }
      expect(hrefs).to include(segments_catalog_path(catalog.key, type: "route", sort: "name_asc"))
    end

    it "offers no way to clear a filter that was never set" do
      get segments_catalog_path(catalog.key)

      expect(page.css(".allure-filter-bar a.btn-ghost-secondary")).to be_empty
    end

    it "clears the sport filter and keeps the kind shown" do
      get segments_catalog_path(catalog.key, type: "route", sports: [ sport.id ])

      clear = page.at_css(".allure-filter-bar a.btn-ghost-secondary")
      expect(clear["href"]).to eq(segments_catalog_path(catalog.key, type: "route"))
    end
  end

  describe "the former address" do
    it "sends `?tab=catalogs&origin=` to the catalog's page, keeping the filters" do
      get segments_path(tab: "catalogs", origin: catalog.key, type: "route", sort: "name_asc", sports: [ sport.id ])

      expect(response).to have_http_status(:moved_permanently)
      expect(response).to redirect_to(
        segments_catalog_path(catalog.key, type: "route", sort: "name_asc", sports: [ sport.id ])
      )
    end

    it "keeps the bare address of a catalog" do
      get segments_path(tab: "catalogs", origin: catalog.key)

      expect(response).to redirect_to(segments_catalog_path(catalog.key))
    end

    it "lands on the cards for an unknown or disabled catalog" do
      get segments_path(tab: "catalogs", origin: "nope")
      expect(response).to have_http_status(:ok)

      disabled = create(:course_catalog, active: false)
      get segments_path(tab: "catalogs", origin: disabled.key)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "a catalog course's page" do
    it "links its catalog badge to the catalog and names its kind" do
      course = create(:catalog_course, :route, catalog:, sport:, name: "Tour du catalogue")

      get segment_path(course)

      header = page.at_css(".page-header .allure-page-header")
      expect(header.at_css(".allure-page-header__context").text).to include(I18n.t("segments.show.pretitles.catalog.route"))
      expect(header.at_css(".allure-page-header__title > .sport-tile.avatar-md")).to be_present
      expect(header.at_css(".allure-page-header__metadata .sport-tile")).to be_nil
      expect(header.at_css(".allure-page-header__metadata").text).to include(sport.label)
      expect(header.at_css(".allure-page-header__metadata a[href='#{segments_catalog_path(catalog.key)}']")).to be_present
      expect(header.at_css(".page-pretitle")).to be_nil
    end
  end
end
