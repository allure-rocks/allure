# frozen_string_literal: true

require "rails_helper"

# The Découvrir tab (docs/dev/SEGMENTS.md §7.1): the map, showing every course
# the viewer may see — the readable shared ones and their own, private ones
# included — with no filter and no cards. It is the default tab of
# `/segments`.
RSpec.describe "Discover page" do
  let(:viewer) { create(:user) }
  let(:owner) { create(:user) }
  let(:sport) { create(:sport) }

  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "allure-test-password" }
  end

  before { sign_in(viewer) }

  it "is the default tab and renders the map with its endpoint and opening position" do
    create(:segment, user: owner, sport:, visibility: "public", name: "Col partagé")
    create(:workout, user: viewer)

    get segments_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(
      'data-controller="segments-map"',
      segments_discover_map_path,
      "data-segments-map-center-value=",
      I18n.t("segments.index.discover_title")
    )
    expect(response.body).not_to include("allure-segment-card", "allure-filter-bar")
    controller = response.parsed_body.at_css('[data-controller="segments-map"]')
    expect(controller["data-segments-map-count-one-value"]).to eq(I18n.t("segments.discover.map.count.one"))
    expect(controller["data-segments-map-count-other-value"])
      .to eq(I18n.t("segments.discover.map.count.other", count: "%{count}"))
  end

  it "opens on the latest real-world outing instead of a newer virtual ride" do
    create(:segment, user: owner, sport:, visibility: "public")
    real_sport = create(:sport, virtual: false)
    virtual_sport = create(:sport, virtual: true)
    real_point = RGeo::Geographic.spherical_factory(srid: 4326).point(6.4074, 45.0710)
    virtual_point = RGeo::Geographic.spherical_factory(srid: 4326).point(166.95501, -11.68342)
    create(:workout, user: viewer, sport: real_sport, start_point: real_point,
           started_at: 2.days.ago)
    create(:workout, user: viewer, sport: virtual_sport, source: "Zwift", start_point: virtual_point,
           started_at: 1.day.ago)

    get segments_path

    controller = response.parsed_body.at_css('[data-controller="segments-map"]')
    expect(JSON.parse(controller["data-segments-map-center-value"])).to eq([ 6.4074, 45.071 ])
  end

  it "has no opening centre for a virtual-only history" do
    create(:segment, user: owner, sport:, visibility: "public")
    virtual_sport = create(:sport, virtual: true)
    virtual_point = RGeo::Geographic.spherical_factory(srid: 4326).point(166.95501, -11.68342)
    create(:workout, user: viewer, sport: virtual_sport, source: "Zwift", start_point: virtual_point)

    get segments_path

    controller = response.parsed_body.at_css('[data-controller="segments-map"]')
    expect(controller["data-segments-map-center-value"]).to be_nil
  end

  it "skips a credited virtual source and continues to an older real workout" do
    create(:segment, user: owner, sport:, visibility: "public")
    real_sport = create(:sport, virtual: false)
    virtual_sport = create(:sport, virtual: true)
    factory = RGeo::Geographic.spherical_factory(srid: 4326)
    virtual_recording = create(:workout, user: owner, sport: virtual_sport, source: "Zwift",
      start_point: factory.point(166.95501, -11.68342), started_at: 3.days.ago)
    create(:workout, :credit, user: viewer, sport: real_sport, credited_from: virtual_recording,
      started_at: 1.day.ago)
    real_point = factory.point(6.4074, 45.0710)
    create(:workout, user: viewer, sport: real_sport, start_point: real_point, started_at: 2.days.ago)

    get segments_path

    controller = response.parsed_body.at_css('[data-controller="segments-map"]')
    expect(JSON.parse(controller["data-segments-map-center-value"])).to eq([ 6.4074, 45.071 ])
  end

  it "feeds the localized region label without labelling a generic map div" do
    create(:segment, user: owner, sport:, visibility: "public", name: "Col partagé")

    get segments_path

    page = response.parsed_body
    controller = page.at_css('[data-controller="segments-map"]')
    target = page.at_css('[data-segments-map-target="canvas"]')
    expect(controller["data-segments-map-region-label-value"]).to eq(I18n.t("segments.discover.map.title"))
    expect(target["aria-label"]).to be_nil
    expect(target["role"]).to be_nil
  end

  it "answers the legacy discover kind with a permanent redirect to the tab" do
    get segments_path(kind: "discover")

    expect(response).to redirect_to(segments_path)
    expect(response).to have_http_status(:moved_permanently)
  end

  it "wires the unit system and the account's basemap into the map" do
    viewer.update!(unit_system: "imperial", theme: "light", route_image_theme: "dark")
    create(:segment, user: owner, sport:, visibility: "public", name: "Col partagé")

    get segments_path

    expect(response.body).to include(
      'data-segments-map-unit-system-value="imperial"',
      'data-segments-map-basemap-theme-value="dark"'
    )
    canvas = Nokogiri::HTML(response.body).at_css('[data-segments-map-target="canvas"]')
    expect(canvas["data-bs-theme"]).to eq("dark")
  end

  it "points at the people directory when nothing is visible yet" do
    get segments_path

    expect(response.body).to include(
      I18n.t("segments.index.discover_empty_title"),
      I18n.t("segments.index.discover_empty_action"),
      people_path
    )
    expect(response.body).not_to include('data-controller="segments-map"')
  end

  it "keeps the map when the viewer only has their own private courses" do
    create(:segment, user: viewer, sport:, visibility: "private", name: "Ma boucle privée")

    get segments_path

    expect(response.body).not_to include(I18n.t("segments.index.discover_empty_title"))
    expect(response.body).to include('data-controller="segments-map"')
  end

  it "carries the tab control with Découvrir active and no action beside the title" do
    get segments_path

    expect(response.body).to include(
      I18n.t("segments.index.tabs.discover"),
      I18n.t("segments.index.tabs.mine")
    )
    page = Nokogiri::HTML(response.body)
    tabs = page.css(".allure-segments-kind-switch .nav-link")
    active = tabs.find { |node| node["aria-current"] == "true" }
    expect(active&.text&.strip).to eq(I18n.t("segments.index.tabs.discover"))
    header = page.at_css(".page-header .allure-page-header")
    expect(header.at_css("h1.page-title").text).to eq(I18n.t("segments.index.title"))
    expect(header.at_css(".page-pretitle, .allure-page-header__actions")).to be_nil
    expect(page.css(".page-header a")).to be_empty
    expect(page.at_css("title").text).to start_with("#{I18n.t("segments.index.title")} · ")
  end

  it "carries the nearby section, anchored to the frame's own read" do
    create(:segment, user: owner, sport:, visibility: "public", name: "Col partagé")
    create(:workout, user: viewer)

    get segments_path
    page = Nokogiri::HTML(response.body)
    frame = page.at_css("turbo-frame#segments-nearby")

    expect(frame["src"]).to eq(segments_nearby_path)
    expect(page.at_css("[data-controller='nearby-list']")["data-nearby-list-anchored-value"]).to eq("true")
  end

  it "lets the nearby list follow the map when the viewer has no anchored workout" do
    create(:segment, user: owner, sport:, visibility: "public", name: "Col partagé")

    get segments_path
    page = Nokogiri::HTML(response.body)
    frame = page.at_css("turbo-frame#segments-nearby")

    expect(frame["src"]).to be_nil
    expect(page.at_css("[data-controller='nearby-list']")["data-nearby-list-anchored-value"]).to eq("false")
    expect(page.text).to include(I18n.t("segments.index.nearby.viewport_hint"))
  end
end
