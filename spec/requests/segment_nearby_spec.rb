# frozen_string_literal: true

require "rails_helper"

# The nearby read behind the Découvrir tab's « around your places » list
# (docs/dev/SEGMENTS.md §7.1): a Turbo Frame of rows, the bbox fallback the map
# drives, private no-store, and never any rendered proximity figure.
RSpec.describe "Nearby list" do
  let(:viewer) { create(:user) }
  let(:sport) { create(:sport) }
  let(:home) { RGeo::Geographic.spherical_factory(srid: 4326).point(6.4074, 45.0710) }

  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "allure-test-password" }
  end

  before { sign_in(viewer) }

  it "renders the anchored list in its frame, without a record column" do
    create(:workout, user: viewer, sport:, start_point: home)
    create(:segment, user: viewer, sport:, name: "Côte proche")

    get segments_nearby_path

    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("private, no-store")
    expect(response.body).to include("<turbo-frame id=\"segments-nearby\">", "Côte proche")
    expect(response.body).not_to include(I18n.t("segments.index.table.record"))
  end

  it "links each row to its course, out of the frame and inside its own row" do
    create(:workout, user: viewer, sport:, start_point: home)
    courses = [ "Côte proche", "Côte voisine" ].map { |name| create(:segment, user: viewer, sport:, name:) }

    get segments_nearby_path

    page = response.parsed_body
    expect(page.css("table.allure-linked-rows tbody tr").size).to eq(courses.size)
    links = page.css("table.allure-linked-rows tbody tr a.stretched-link")
    expect(links.map { it["href"] }).to match_array(courses.map { segment_path(it) })
    expect(page.css("a.stretched-link").map { it["data-turbo-frame"] }.uniq).to eq([ "_top" ])
  end

  it "renders the empty state of the anchors" do
    create(:workout, user: viewer, sport:, start_point: home)

    get segments_nearby_path

    expect(response.body).to include(I18n.t("segments.index.nearby.empty_anchored_title"))
  end

  it "falls back to the viewport the map names when the viewer has no anchors" do
    create(:segment, user: viewer, sport:, name: "Dans la vue")

    get segments_nearby_path, params: { bbox: "6.40,45.06,6.42,45.08" }

    expect(response.body).to include("Dans la vue")
    expect(response.body).not_to include(I18n.t("segments.index.nearby.empty_anchored_title"))
  end

  it "answers 400 for a malformed or nonsensical viewport" do
    get segments_nearby_path, params: { bbox: "not-a-viewport" }
    expect(response).to have_http_status(:bad_request)

    get segments_nearby_path, params: { bbox: "6.42,45.06,6.40,45.08" }
    expect(response).to have_http_status(:bad_request)
  end

  it "requires authentication" do
    delete session_path

    get segments_nearby_path

    expect(response).to redirect_to(new_session_path)
  end
end
