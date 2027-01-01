# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Stats" do
  let(:user) { create(:user) }

  def sign_in_as(u = user)
    post session_path, params: { email_address: u.email_address, password: "allure-test-password" }
  end

  it "requires authentication" do
    get by_time_stats_path
    expect(response).to redirect_to(new_session_path)

    get by_sport_stats_path
    expect(response).to redirect_to(new_session_path)
  end

  it "shows an empty state with no workouts" do
    sign_in_as

    get by_time_stats_path
    expect(response.body).to include(I18n.t("stats.empty.title"))

    get by_sport_stats_path
    expect(response.body).to include(I18n.t("stats.empty.title"))
  end

  it "uses subject titles, a Statistics parent and a bare segmented granularity control" do
    sign_in_as

    get stats_path
    hub_header = response.parsed_body.at_css(".page-header .allure-page-header")
    expect(hub_header.at_css("h1.page-title").text).to eq(I18n.t("stats.hub.title"))
    expect(hub_header.at_css(".page-pretitle, .allure-page-header__context")).to be_nil

    {
      by_time_stats_path => "stats.by_time.title",
      by_sport_stats_path => "stats.by_sport.title",
      heart_rate_stats_path => "stats.heart_rate.title"
    }.each do |path, title_key|
      get path
      page = response.parsed_body
      header = page.at_css(".page-header .allure-page-header")
      title = I18n.t(title_key)
      parent = header.at_css(".allure-page-header__parent")
      expect(header.at_css("h1.page-title").text).to eq(title)
      expect(parent["href"]).to eq(stats_path)
      expect(parent.text.strip).to eq(I18n.t("stats.hub.title"))
      expect(page.at_css("title").text).to start_with("#{title} · #{I18n.t('stats.hub.title')} · ")
      expect(header.at_css(".page-pretitle")).to be_nil
    end

    get by_time_stats_path(time: "month")
    page = response.parsed_body
    nav = page.at_css(".page-body nav.nav.nav-segmented.nav-sm[aria-label='#{I18n.t('stats.by_time.granularity_label')}']")
    expect(nav).to be_present
    expect(nav.ancestors(".card")).to be_empty
    expect(nav.css("a.nav-link").size).to eq(4)
    expect(nav.at_css("a.active[aria-current='true']").text).to eq(I18n.t("stats.granularities.month"))
    expect(nav.css(".btn-primary, .btn-outline-primary")).to be_empty
  end

  it "shows per-sport tables with periods and values" do
    running = catalog_sport("running")
    workout = create(:workout, user:, sport: running, distance: 5000)
    sign_in_as

    get by_time_stats_path(time: "month")

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("stats.metrics.total_distance"))
    expect(response.body).to include(I18n.l(workout.started_at.to_date, format: :month_year))
  end

  it "puts each average under its total, only for a row of several activities" do
    running = catalog_sport("running")
    create(:workout, user:, sport: running, distance: 5000, started_at: Time.zone.parse("2026-02-15 08:00:00"))
    2.times { |i| create(:workout, user:, sport: running, distance: 3000, started_at: Time.zone.parse("2026-03-1#{i} 08:00:00")) }
    sign_in_as

    get by_time_stats_path(time: "month")

    table = response.parsed_body.at_css(".table-responsive table")
    expect(table.css("thead th").map(&:text)).to eq([
      I18n.t("stats.by_time.period"), "Activités", "Distance", "Durée", "Calories",
      "Dénivelé positif", "Dénivelé négatif", "Allure"
    ])
    march, february = table.css("tbody tr").map { |row| row.css("td")[2] }.sort_by { it.text.include?("5,0") ? 1 : 0 }
    expect(march.at_css("[aria-hidden='true']").text).to eq("moy. 3,0 km")
    expect(march.at_css(".visually-hidden").text).to eq("#{I18n.t('stats.metrics.average_distance')} : 3,0 km")
    expect(february.text.squish).to eq("5,0 km")
    expect(response.parsed_body.at_css("ul.allure-card-list").text).to include(I18n.t("stats.metrics.average_distance"))

    get by_sport_stats_path

    headers = response.parsed_body.css(".table-responsive thead th").map(&:text)
    expect(headers.size).to eq(7)
  end

  it "localizes table periods and chart locale in French" do
    running = catalog_sport("running")
    create(:workout, user:, sport: running, distance: 5000, started_at: Time.zone.parse("2026-02-15 08:00:00"))
    sign_in_as

    get by_time_stats_path(time: "month")

    expect(response.body).to include("février 2026")
    expect(response.body).not_to include("February 2026")
    expect(response.body).to include("data-stats-chart-locale-value=\"fr\"")
  end

  it "hides masked metrics per sport display" do
    create(:workout, user:, sport: catalog_sport("running"))
    sign_in_as

    get by_time_stats_path(time: "month")

    expect(response.body).to include(I18n.t("stats.metrics.average_pace"))
    expect(response.body).not_to include(I18n.t("stats.metrics.average_speed"))
  end

  it "renders rowing average pace over 500 m and hides its speed column" do
    create(:workout, user:, sport: catalog_sport("rowing"), distance: 5_000, duration: 1_250,
                     moving_time: 1_200, pause_time: 50, average_pace: 240, average_speed: 4.16)
    sign_in_as

    get by_time_stats_path(time: "month")

    expect(response.body).to include(I18n.t("stats.metrics.average_pace"))
    expect(response.body).to include(I18n.t("units.pace.per_500m"))
    expect(response.body).not_to include(I18n.t("stats.metrics.average_speed"))
  end

  it "formats values in the viewer's unit system" do
    user.update!(unit_system: "imperial")
    create(:workout, user:, sport: create(:sport), distance: 1609.344)
    sign_in_as

    get by_time_stats_path(time: "month")

    text = response.parsed_body.at_css(".page-body").text
    expect(text).to include("mi")
    expect(text).not_to include("km")
  end

  it "shows only the current user's stats" do
    other = create(:user)
    create(:workout, user: other, sport: create(:sport), distance: 9000)
    sign_in_as

    get by_time_stats_path(time: "month")

    expect(response.body).to include(I18n.t("stats.empty.title"))
  end

  it "serves JSON buckets with private cache headers" do
    create(:workout, user:, sport: create(:sport))
    sign_in_as

    get by_time_stats_path(time: "month", format: :json)

    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("private, no-store")
    buckets = JSON.parse(response.body)["buckets"]
    expect(buckets.length).to eq(1)
    expect(buckets.first).to include("period", "sport_id", "total_workouts", "total_distance")
  end

  it "serves JSON sports rollup" do
    create(:workout, user:, sport: create(:sport))
    sign_in_as

    get by_sport_stats_path(format: :json)

    expect(response).to have_http_status(:ok)
    sports = JSON.parse(response.body)["sports"]
    expect(sports.length).to eq(1)
    expect(sports.first).to include("sport_id", "total_workouts")
    expect(sports.first).not_to have_key("period")
  end

  it "returns 404 for unknown granularity or sport" do
    sign_in_as

    get by_time_stats_path(time: "decade")
    expect(response).to have_http_status(:not_found)

    get by_time_stats_path(time: "month", sport_id: 0)
    expect(response).to have_http_status(:not_found)
  end

  it "puts a short, fully spoken average beside the phone total only for several activities" do
    running = catalog_sport("running")
    create(:workout, user:, sport: running, distance: 5000, started_at: Time.zone.parse("2026-02-15 08:00:00"))
    2.times { |index| create(:workout, user:, sport: running, distance: 3000, started_at: Time.zone.parse("2026-03-1#{index} 08:00:00")) }
    sign_in_as

    get by_time_stats_path(time: "month")

    phone = response.parsed_body.at_css("ul.allure-card-list")
    average = phone.at_css(".stat-list-average")
    expect(average).to be_present
    expect(average.at_css("[aria-hidden='true']").text).to eq("moy. 3,0 km")
    expect(average.at_css(".visually-hidden").text).to eq("#{I18n.t('stats.metrics.average_distance')} : 3,0 km")
    expect(average.ancestors(".allure-table-nums").first).to be_present

    get by_sport_stats_path
    sport_average = response.parsed_body.at_css("ul.allure-card-list .stat-list-average")
    expect(sport_average).to be_present
    expect(sport_average.at_css("[aria-hidden='true']").text).to eq("moy. 3,67 km")
  end

  it "dashes unmeasured distance-derived figures in tables and phone lists" do
    strength = create(:sport, label: "Strength", pace_speed_display: "speed")
    create(:workout, user:, sport: strength, distance: 0, average_speed: 0, average_pace: 0,
           calories: nil, ascent: 0, descent: 0)
    sign_in_as

    get by_time_stats_path(time: "month")

    page = response.parsed_body
    expect(page.at_css(".table-responsive tbody").text).to include("—")
    expect(page.at_css(".table-responsive tbody").text).not_to include("0,0 km/h")
    expect(page.at_css("ul.allure-card-list").text).to include("—")
    expect(page.at_css("ul.allure-card-list").text).not_to include("0,0 km/h")
    expect(page.at_css(".table-responsive tbody").text).to include("0 m")
  end

  it "distinguishes unrecorded calories in HTML without changing JSON" do
    running = catalog_sport("running")
    create(:workout, user:, sport: running, started_at: Time.zone.parse("2026-01-15 08:00:00"), calories: nil)
    create(:workout, user:, sport: running, started_at: Time.zone.parse("2026-02-15 08:00:00"), calories: 0)
    create(:workout, user:, sport: running, started_at: Time.zone.parse("2026-03-15 08:00:00"), calories: nil)
    create(:workout, user:, sport: running, started_at: Time.zone.parse("2026-03-16 08:00:00"), calories: 0)
    sign_in_as

    get by_time_stats_path(time: "month")

    rows = response.parsed_body.css(".table-responsive tbody tr")
    expect(rows[0].css("td")[4].text.squish).to eq("—")
    expect(rows[1].css("td")[4].text.squish).to eq("0")
    expect(rows[2].css("td")[4].text.squish).to eq("0")

    get by_time_stats_path(time: "month", format: :json)
    buckets = JSON.parse(response.body).fetch("buckets")
    expect(buckets.map { |bucket| bucket.fetch("total_calories") }).to eq([ 0, 0, 0 ])
    expect(buckets).to all(satisfy { |bucket| !bucket.key?("calories_recorded") })
  end
end
