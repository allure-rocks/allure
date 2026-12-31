# frozen_string_literal: true

require "rails_helper"
require "pagy/toolbox/paginators/offset"

RSpec.describe "Pagination" do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  def stub_pagy_pages(page: nil, segments_page: nil, count: nil)
    allow(Pagy::OffsetPaginator).to receive(:paginate) do |_collection, options|
      page_key = options[:page_key] || "page"
      requested_page = options[:page] || options[:request].resolve_page
      requested_page = page if page
      requested_page = segments_page if page_key == "segments_page" && segments_page
      total = count.nil? ? (options[:limit] || 20) : count
      [ Pagy::Offset.new(**options.merge(count: total, page: requested_page)), [] ]
    end
  end

  def expect_last_page_redirect(key: "page", params: {})
    expect(response).to have_http_status(:found)
    query = Rack::Utils.parse_nested_query(URI.parse(response.location).query)
    expect(query[key]).to eq("1")
    params.each { |name, value| expect(query[name]).to eq(value) }
  end

  it "keeps direct Pagy calls out of member controllers" do
    controllers = Dir[Rails.root.join("app/controllers/**/*_controller.rb")].reject { |path| path.include?("/admin/") }
    calls = controllers.flat_map do |path|
      File.readlines(path).each_with_index.filter_map do |line, index|
        [ path, index + 1 ] if line.match?(/^\s*.*\bpagy\(/)
      end
    end

    expect(calls).to be_empty
  end

  it "returns an out-of-range workout page to the last page with its filters" do
    stub_pagy_pages

    get workouts_path(view: "table", page: 2, sort: "distance_desc", locale: "en")

    expect_last_page_redirect(params: { "view" => "table", "sort" => "distance_desc", "locale" => "en" })
  end

  it "redirects before rendering the out-of-range page" do
    stub_pagy_pages
    expect_any_instance_of(WorkoutsController).not_to receive(:render)

    get workouts_path, params: { page: 2 }

    expect_last_page_redirect
  end

  it "redirects a HEAD request before rendering" do
    stub_pagy_pages

    head workouts_path, params: { page: 2 }

    expect_last_page_redirect
  end

  it "returns an out-of-range segment list page with its tab and sort" do
    stub_pagy_pages

    get segments_path, params: { tab: "mine", page: 9, sort: "name_asc", locale: "fr" }

    expect_last_page_redirect(params: { "tab" => "mine", "sort" => "name_asc", "locale" => "fr" })
  end

  it "returns an out-of-range catalog page with its type and sort" do
    catalog = create(:course_catalog)
    stub_pagy_pages

    get segments_catalog_path(catalog.key), params: { type: "segment", page: 9, sort: "name_asc" }

    expect_last_page_redirect(params: { "type" => "segment", "sort" => "name_asc" })
  end

  it "returns an out-of-range segment-source page with its filters" do
    stub_pagy_pages

    get new_segment_path, params: { page: 2, place: "Atlantis", kind: "route" }

    expect_last_page_redirect(params: { "place" => "Atlantis", "kind" => "route" })
  end

  it "returns an out-of-range nearby page with its viewport" do
    stub_pagy_pages

    get segments_nearby_path, params: { page: 2, bbox: "6.40,45.06,6.42,45.08" }

    expect_last_page_redirect(params: { "bbox" => "6.40,45.06,6.42,45.08" })
  end

  it "returns an out-of-range feed page with its Public switch and locale" do
    stub_pagy_pages

    get feed_path, params: { page: 2, public: "1", locale: "en" }

    expect_last_page_redirect(params: { "public" => "1", "locale" => "en" })
  end

  it "returns an out-of-range notification page with its filter" do
    stub_pagy_pages

    get notifications_path, params: { page: 2, filter: "unread", locale: "fr" }

    expect_last_page_redirect(params: { "filter" => "unread", "locale" => "fr" })
  end

  it "returns an out-of-range people page with its tab and search" do
    stub_pagy_pages

    get people_path, params: { tab: "followers", page: 2, q: "marie", locale: "en" }

    expect_last_page_redirect(params: { "tab" => "followers", "q" => "marie", "locale" => "en" })
  end

  it "returns an out-of-range profile journal page with its filters" do
    stub_pagy_pages

    get profile_path(user.username), params: { page: 2, sport: "label:Hiking", period: "year", locale: "fr" }

    expect_last_page_redirect(params: { "sport" => "label:Hiking", "period" => "year", "locale" => "fr" })
  end

  it "keeps the notes page key on a remote profile" do
    actor = create(:actor, acct: "demo@remote.example", handle: "demo@remote.example")
    stub_pagy_pages(page: 2, segments_page: 1)

    get remote_profile_path(actor.acct), params: { page: 2, segments_page: 1, sport: "label:Hiking", period: "year" }

    expect_last_page_redirect(params: { "segments_page" => "1", "sport" => "label:Hiking", "period" => "year" })
  end

  it "keeps the independent segments page key on a remote profile" do
    actor = create(:actor, acct: "demo@remote.example", handle: "demo@remote.example")
    stub_pagy_pages(page: 1, segments_page: 2)

    get remote_profile_path(actor.acct), params: { page: 1, segments_page: 2, sport: "label:Hiking", period: "year" }

    expect_last_page_redirect(key: "segments_page", params: { "page" => "1", "sport" => "label:Hiking", "period" => "year" })
  end

  it "does not redirect the endless-scroll loader" do
    stub_pagy_pages

    get workouts_path, params: { page: 2, view: "card" }, headers: { "X-Requested-With" => "XMLHttpRequest" }

    expect(response).to have_http_status(:ok)
  end

  it "does not redirect a JSON request when the action answers it" do
    stub_const("PaginationJsonController", Class.new(ActionController::Base) do
      include MemberPagination

      def signed_in? = true

      def index
        @pagy, = member_pagy(User.all, limit: 20)
        render json: { page: @pagy.page }
      end
    end)

    with_routing do |routes|
      routes.draw { get "/pagination-json", to: "pagination_json#index" }
      stub_pagy_pages

      get "/pagination-json", params: { page: 2, format: :json }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq("page" => 2)
    end
  end

  it "does not redirect a Turbo Frame request" do
    stub_pagy_pages

    get segments_nearby_path, params: { page: 2 }, headers: { "Turbo-Frame" => "segments-nearby" }

    expect(response).to have_http_status(:ok)
  end

  it "keeps the empty state instead of redirecting an empty list" do
    stub_pagy_pages(count: 0)

    get workouts_path, params: { page: 99 }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("workouts.index.empty.title"))
  end

  it "returns to the last page after the last item on that page is deleted" do
    21.times { create(:workout, user:) }

    get workouts_path, params: { page: 2 }
    expect(response).to have_http_status(:ok)

    user.workouts.order(:id).offset(20).first.destroy!
    get workouts_path, params: { page: 2 }

    expect_last_page_redirect
  end

  it "keeps the flash through a real session revoke and the last-page redirect" do
    oldest = user.sessions.create!(user_agent: "Oldest", ip_address: "10.0.0.1", last_seen_at: 2.hours.ago)
    9.times do |index|
      user.sessions.create!(user_agent: "Agent #{index}", ip_address: "10.0.0.#{index + 2}",
                            last_seen_at: 1.hour.ago + index.minutes)
    end

    # The current session plus these ten make eleven rows. The oldest is the
    # only row on page two; revoking it returns to that now-empty page.
    delete settings_security_session_path(oldest, page: 2)
    expect(response).to redirect_to(settings_security_path(page: 2))

    follow_redirect!
    expect(response).to redirect_to(settings_security_path(page: 1))

    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("settings.security.sessions.revoked"))
  end
end
