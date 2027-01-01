# frozen_string_literal: true

require "rails_helper"
require "vips"

RSpec.describe "Year review" do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, time_zone: "Europe/Paris", week_start: "monday") }
  let(:running) { catalog_sport("running") }
  let(:cycling) { catalog_sport("cycling") }
  let(:native_agent) { "Allure iOS/1.0 Hotwire Native iOS; bridge-components: [topbar]" }

  around do |example|
    travel_to(Time.zone.local(2027, 1, 15, 12)) { example.run }
  end

  def create_year_workout(user:, sport:, started_at:, **attributes)
    distance = attributes.fetch(:distance, 1_000.0)
    moving_time = attributes.fetch(:moving_time, 600)
    defaults = {
      distance:, moving_time:, ascent: 100.0,
      duration: moving_time + 60, pause_time: 60,
      average_speed: moving_time.positive? ? distance.to_f / moving_time : 0.0
    }
    create(:workout, user:, sport:, started_at:, **defaults.merge(attributes))
  end

  def screen_names
    response.parsed_body.css("[data-year-review-target='screen']").map { |screen| screen["data-screen"] }
  end

  it "redirects a signed-out visitor and rejects malformed, empty and future years" do
    detailed_exceptions = Rails.application.env_config["action_dispatch.show_detailed_exceptions"]
    Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = false

    get year_review_path(year: 2026)
    expect(response).to redirect_to(new_session_path)

    sign_in_as(user)
    get "/me/year/26"
    expect(response).to have_http_status(:not_found)

    get year_review_path(year: 2025), env: { "action_dispatch.show_detailed_exceptions" => false }
    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body.at_css(".empty-title").text).to eq(I18n.t("errors.not_found.title"))

    get year_review_path(year: 2028), env: { "action_dispatch.show_detailed_exceptions" => false }
    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body.at_css(".empty-title").text).to eq(I18n.t("errors.not_found.title"))
  ensure
    Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = detailed_exceptions
  end

  it "does not disguise a service bug as a missing year" do
    service = instance_double(Stats::YearReview)
    allow(service).to receive(:call).and_raise(ArgumentError, "real service bug")
    allow(Stats::YearReview).to receive(:new).and_return(service)
    sign_in_as(user)

    expect { get year_review_path(year: 2026) }.to raise_error(ArgumentError, "real service bug")
  end

  it "renders the owner's complete story without site chrome or server-side inert screens" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    sign_in_as(user)

    get year_review_path(year: 2026)

    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to include("private", "no-store")
    expect(year_review_path(year: 2026)).to eq("/me/year/2026")
    page = response.parsed_body
    expect(page.at_css("body.year-review-layout")).to be_present
    expect(page.at_css("header.navbar")).to be_nil
    expect(page.at_css(".year-review__close")["href"]).to eq(me_path)
    expect(page.css("[data-year-review-target='screen'][inert]")).to be_empty
    expect(page.css("[data-year-review-target='screen'][aria-hidden]")).to be_empty
    expect(page.css("[data-year-review-target='controls']:not([hidden])")).to be_empty
    expect(page.css("[style]")).to be_empty
    expect(page.css("script:not([src])")).to be_empty
    expect(page.css("[data-future='true']")).to be_empty
    expect(page.css(".year-review__previous")).to be_empty
    expect(page.css("svg.year-review__illustration")).not_to be_empty
  end

  it "keeps the application frame in the iOS companion" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    sign_in_as(user)

    get year_review_path(year: 2026), headers: { "User-Agent" => native_agent }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.at_css("body.native-app")).to be_present
    expect(response.parsed_body.at_css("header.navbar")).to be_present
    expect(response.parsed_body.at_css("body.year-review-layout")).to be_nil
  end

  # The full-screen companion looks for the story's element, and draws the status
  # bar's text from the theme colour the story keeps up to date (DESIGN.md §7.7).
  it "keeps the two hooks a full-screen companion relies on" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    sign_in_as(user)

    get year_review_path(year: 2026), headers: { "User-Agent" => native_agent }

    page = response.parsed_body
    expect(page.css("[data-controller~='year-review']").length).to eq(1)
    expect(page.css("head meta[name='theme-color']").length).to eq(1)
  end

  it "never includes another member's figures, title or data check" do
    own = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10), title: "Own quiet workout")
    create_year_workout(user: create(:user), sport: running, started_at: Time.utc(2026, 5, 1, 10),
      distance: 90_000, title: "Other member secret", contested_metrics: [ "distance" ])
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    expect(page.text).to include("Own quiet workout")
    expect(page.text).not_to include("Other member secret")
    expect(page.at_css("[data-figure='total-distance']")["data-value"].to_f).to eq(own.distance)
    expect(page.at_css("[data-figure='opening-workouts']")["data-value"].to_i).to eq(1)
    expect(page.at_css("[data-year-review-target='check']")).to be_nil
  end

  it "skips screens without data without reordering the remaining screens" do
    workout = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10),
      distance: 0, moving_time: 0, ascent: 0, start_point: nil, bounds: nil)
    Record.where(user:).delete_all
    EffortRecord.where(user:).delete_all
    PowerRecord.where(user:).delete_all
    sign_in_as(user)

    get year_review_path(year: 2026)

    expect(response).to have_http_status(:ok)
    expect(screen_names).to eq(%w[opening time months recap])
    expect(workout.reload.moving_time).to eq(0)
  end

  it "puts a calm data-check step before the story and lists at most three workouts" do
    4.times do |index|
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, index + 1, 10),
        contested_metrics: [ "distance" ])
    end
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    check = page.at_css("[data-year-review-target='check']")
    expect(check).to be_present
    expect(check.text).to include("4 activités")
    expect(check.css(".year-review__check-link").length).to eq(3)
    expect(check.text).to include(I18n.t("year_review.check.reasons.contested_metrics"))
    expect(check.text).to include(I18n.t("year_review.check.more", count: 1, formatted_count: "1"))
    expect(check.at_css(".year-review__primary-action").text).to eq(I18n.t("year_review.check.start"))
    expect(page.css("[data-year-review-target='screen']")).not_to be_empty
  end

  it "uses live-year wording and marks the uncovered tail of the whole-year grid" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 1, 15, 10))
    sign_in_as(user)

    travel_to(Time.zone.local(2026, 6, 30, 12))
    get year_review_path(year: 2026)

    page = response.parsed_body
    expect(page.at_css("#year-review-opening-title").text.squish)
      .to eq(I18n.t("year_review.opening.title_live", year: 2026))
    expect(page.at_css(".year-review__live-note").text.squish)
      .to include(I18n.l(Date.new(2026, 6, 30), format: :long))
    weeks = page.at_css("[data-layout='weeks']")
    months = page.at_css("[data-layout='months']")
    expect(weeks.css("[data-year-review-target='day']").length).to eq(365)
    expect(months.css("[data-year-review-target='day']").length).to eq(365)
    expect(weeks.css("[data-year-review-target='day'][data-future='true']").length).to eq(184)
    expect(months.css("[data-year-review-target='day'][data-future='true']").length).to eq(184)
  end

  it "renders every locale with its own translated story" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    sign_in_as(user)

    User::LOCALES.each do |locale|
      get year_review_path(year: 2026, locale:)

      expect([ locale, response.status ]).to eq([ locale, 200 ])
      expect([ locale, response.parsed_body.at_css("html")["lang"] ]).to eq([ locale, locale ])
      expect([ locale, response.parsed_body.at_css("#year-review-opening-title").text.squish ]).to eq(
        [ locale, I18n.t("year_review.opening.title_complete", year: 2026, locale:) ]
      )
    end
  end

  it "formats distance and elevation in imperial units" do
    user.update!(locale: "en", unit_system: "imperial")
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10),
      distance: 1_609.344, ascent: 304.8)
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    expect(page.at_css("[data-figure='total-distance']").text).to eq("1.0 mi")
    expect(page.at_css("[data-figure='total-ascent']").text).to eq("1,000 ft")
  end

  it "uses natural comparisons, dashes for empty months and no empty previous-year line" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 3, 1, 10),
      distance: 100_000, ascent: 2_832.68)
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    review = Stats::YearReview.new(user:, year: 2026, today: Date.new(2027, 1, 15)).call
    { "distance" => review.distance_comparison, "elevation" => review.elevation_comparison }.each do |screen, comparison|
      sentence = page.at_css("[data-screen='#{screen}'] .year-review__comparison-year").text
      expect(sentence).to include(I18n.t("year_review.references.subjects.#{comparison.key}", locale: :fr))
      expect(sentence).not_to include("×")
    end
    expect(page.css(".year-review__month-value").first.text).to eq("—")
    expect(page.at_css(".year-review__busiest").text.squish).to start_with("Votre plus gros mois : mars, avec 10 min en mouvement")
    expect(page.css(".year-review__previous")).to be_empty

    User::LOCALES.each do |locale|
      get year_review_path(year: 2026, locale:)
      expect([ locale, response.status ]).to eq([ locale, 200 ])
      expect(response.parsed_body.at_css("[data-screen='distance'] .year-review__comparison-year").text).not_to include("×")
      expect(response.parsed_body.at_css("[data-screen='elevation'] .year-review__comparison-year").text).not_to include("×")
    end

    create_year_workout(user:, sport: running, started_at: Time.utc(2025, 3, 1, 10), distance: 500)
    get year_review_path(year: 2026)
    expect(response.parsed_body.css(".year-review__previous")).not_to be_empty
  end

  it "shows at most five varied records and links the remaining count" do
    workout = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    Record.where(user:).delete_all
    EffortRecord.where(user:).delete_all
    PowerRecord.where(user:).delete_all
    %w[FD HA LD].each do |type|
      Record.create!(user:, sport: running, record_type: type, value: workout.distance,
        workout:, workout_started_at: workout.started_at)
    end
    create(:effort_record, user:, sport: running, workout:, distance_key: "km5", workout_started_at: workout.started_at)
    create(:effort_record, user:, sport: running, workout:, distance_key: "km10", workout_started_at: workout.started_at)
    create(:power_record, user:, sport: running, workout:, workout_started_at: workout.started_at)
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    records = page.css("[data-year-review-target='record']")
    expect(records.length).to eq(5)
    expect(records.map { |record| record["data-record-kind"] }.uniq.length).to eq(3)
    more = page.at_css(".year-review__records-more a")
    expect(more["href"]).to eq(records_path)
    expect(more.text).to eq(I18n.t("year_review.records.more", count: 1, formatted_count: "1"))
  end

  it "draws separate inline SVG paths and no track for a positionless outing" do
    workout = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10), moving_time: 3_600)
    create(:track_segment, workout:, position: 0)
    create(:track_segment, workout:, position: 1, points: [
      { "t" => 0, "d" => 0.0, "lat" => 45.1, "lon" => 6.5 },
      { "t" => 60, "d" => 250.0, "lat" => 45.101, "lon" => 6.501 }
    ])
    sign_in_as(user)

    get year_review_path(year: 2026)

    paths = response.parsed_body.css("[data-year-review-target='trackPath']")
    expect(paths.length).to eq(2)
    expect(paths.map { |path| path["data-track-segment"] }).to eq(%w[0 1])
    expect(paths).to all(satisfy { |path| path["d"].start_with?("M ") })

    other = create(:user)
    create(:workout, :manual, user: other, sport: running, started_at: Time.utc(2026, 6, 1, 10))
    sign_in_as(other)
    get year_review_path(year: 2026)

    expect(response.parsed_body.at_css("[data-screen='outing']")).to be_present
    expect(response.parsed_body.css("[data-year-review-target='trackPath']")).to be_empty
    expect(response.parsed_body.at_css(".year-review__no-track").text)
      .to eq(I18n.t("year_review.outing.no_track", locale: other.locale))
  end

  it "shows records still standing" do
    workout = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    Record.where(user:).delete_all
    EffortRecord.where(user:).delete_all
    PowerRecord.where(user:).delete_all
    Record.create!(user:, sport: running, record_type: "FD", value: workout.distance,
      workout:, workout_started_at: workout.started_at)
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    expect(page.at_css("[data-screen='records']")).to be_present
    expect(page.at_css(".year-review__record-label").text).to eq(I18n.t("records.types.fd"))
  end

  describe "sharing from the recap" do
    before do
      user.update!(display_name: "Ada Story")
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
      sign_in_as(user)
    end

    it "offers a plain download without JavaScript and a closed sheet with it" do
      get year_review_path(year: 2026)

      page = response.parsed_body
      share = page.at_css("[data-screen='recap'] [data-year-review-target='share']")
      fallback = share.at_css("a[data-year-review-target='shareFallback']")
      expect(fallback["href"]).to eq(year_review_image_path(2026))
      expect(fallback["data-turbo"]).to eq("false")
      expect(share.at_css("button[data-action='year-review-share#open']")["hidden"]).not_to be_nil

      sheet = page.at_css("dialog[data-year-review-share-target='dialog']")
      expect(sheet["open"]).to be_nil
      expect(sheet.at_css(".year-review-share__privacy").text).to eq(I18n.t("year_review.share.privacy", locale: :fr))
      expect(sheet.text).to include("Ada Story")
      expect(sheet.css("input[name='year-review-share-format']").map { it["value"] }).to eq(%w[story square])
      expect(sheet.css("input[name='year-review-share-style']").map { it["value"] }).to eq(%w[aurora editorial pop])
      expect(sheet.at_css("input[role='switch']")["checked"]).not_to be_nil
      # Nothing is fetched until the sheet opens.
      expect(sheet.at_css("img")["src"]).to be_nil
      expect(sheet.at_css("button[data-year-review-share-target='share']")).to be_present
      expect(sheet.at_css("a[data-year-review-share-target='download']")["href"]).to eq(year_review_image_path(2026))
      expect(sheet.css("[data-controller~='bridge--download']")).to be_empty
    end

    it "hands the image to the companion's download bridge" do
      get year_review_path(year: 2026),
        headers: { "User-Agent" => "Allure iOS/1.0 Hotwire Native iOS; bridge-components: [topbar download]" }

      sheet = response.parsed_body.at_css("dialog.year-review-share")
      link = sheet.at_css("a[data-controller='bridge--download']")
      expect(link["data-bridge--download-url-value"]).to eq(year_review_image_path(2026))
      expect(sheet.css("button[data-year-review-share-target='share']")).to be_empty
    end

    it "asks an older companion, which cannot save a file, to share or update" do
      get year_review_path(year: 2026), headers: { "User-Agent" => native_agent }

      sheet = response.parsed_body.at_css("dialog.year-review-share")
      expect(sheet.at_css("button[data-year-review-share-target='share']")).to be_present
      expect(sheet.css("a[data-year-review-share-target='download']")).to be_empty
      expect(sheet.at_css("[data-year-review-share-target='unsupported']")).to be_present
    end
  end

  describe "the facts" do
    let(:fact_text) { "Une seule sortie a fait 25 % du dénivelé de l’année." }

    before do
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
      sign_in_as(user)
    end

    def page_with(facts)
      told = facts.to_h do |screen, display|
        [ screen, Allure::Insights::YearFact.new(id: "test:#{screen}", kind: "test", display:, value: nil,
          workout_ids: [], weight: 1) ]
      end
      allow(Stats::YearHighlights).to receive(:new).and_return(instance_double(Stats::YearHighlights, call: told))
      get year_review_path(year: 2026)
      response.parsed_body
    end

    it "tells a screen's fact, and leaves the others as they were" do
      page = page_with("distance" => fact_text)

      expect(page.css(".year-review__note").map { it.text.squish }).to eq([ fact_text ])
      expect(page.css("section.has-note").map { it["data-screen"] }).to eq(%w[distance])
      expect(page.at_css("dialog.year-review-share").text).not_to include(fact_text)
    end

    it "escapes what a fact quotes" do
      note = page_with("distance" => "Avec <b>Paul</b>.").at_css(".year-review__note-fact")

      expect(note.text).to eq("Avec <b>Paul</b>.")
      expect(note.css("b")).to be_empty
    end
  end

  describe "dates and units" do
    before do
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
      sign_in_as(user)
    end

    it "writes the first of a month as French does" do
      get year_review_path(year: 2026)

      recap = response.parsed_body.at_css(".year-review__live-note").text.squish
      expect(recap).to include("du 1er janvier 2026")
    end

    it "names miles on the distance screen for a member who reads them" do
      user.update!(unit_system: "imperial", locale: "en")
      get year_review_path(year: 2026)

      expect(response.parsed_body.at_css("#year-review-distance-title").text).to eq("The miles went by")
    end
  end

  describe "the shared image" do
    before { create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10)) }

    def without_detailed_errors
      previous = Rails.application.env_config["action_dispatch.show_detailed_exceptions"]
      Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = false
      yield
    ensure
      Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = previous
    end

    def dimensions
      image = Vips::Image.new_from_buffer(response.body, "")
      [ image.width, image.height ]
    end

    it "asks a signed-out visitor to sign in" do
      get year_review_image_path(2026)

      expect(response).to redirect_to(new_session_path)
    end

    it "downloads a private PNG with a plain file name" do
      sign_in_as(user)

      get year_review_image_path(2026)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/png")
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
      expect(response.headers["Content-Disposition"]).to start_with(%(attachment; filename="allure-2026-story.png"))
      expect(dimensions).to eq([ 1080, 1920 ])
    end

    it "serves the preview inline, in the chosen format and style, with or without the name" do
      sign_in_as(user)
      expect(Stats::YearReviewCard).to receive(:new).with(hash_including(account_name: false)).and_call_original

      get year_review_image_path(2026, format_name: "square", style: "pop", name: "0", preview: "1")

      expect(response).to have_http_status(:ok)
      expect(response.headers["Content-Disposition"]).to start_with(%(inline; filename="allure-2026-square.png"))
      expect(dimensions).to eq([ 1080, 1080 ])
    end

    it "answers 404 like the story, and to values it does not know" do
      sign_in_as(user)
      paths = [
        year_review_image_path(2025), year_review_image_path(2028), "/me/year/26/image",
        year_review_image_path(2026, format_name: "poster"), year_review_image_path(2026, style: "neon"),
        year_review_image_path(2026, name: "yes"), year_review_image_path(2026, format_name: ""),
        "/me/year/2026/image?format_name[]=story"
      ]

      without_detailed_errors do
        paths.each do |path|
          get path
          expect([ path, response.status ]).to eq([ path, 404 ])
        end
      end
    end

    it "draws only the signed-in member's year" do
      other = create(:user)
      sign_in_as(other)

      without_detailed_errors { get year_review_image_path(2026) }

      expect(response).to have_http_status(:not_found)
    end

    it "limits how often one account draws it" do
      sign_in_as(user)
      allow(YearReviewsController.cache_store).to receive(:increment)
        .and_return(YearReviewsController::IMAGE_REQUESTS_PER_MINUTE + 1)

      get year_review_image_path(2026)

      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(YearReviewsController.cache_store).to have_received(:increment)
        .with(a_string_ending_with("year-review-image:#{user.id}"), 1, anything)

      get year_review_path(year: 2026)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "the ways in" do
    # With a second factor, or a later sign-in is sent to set one up.
    let(:user) { create(:user, :with_totp, time_zone: "Europe/Paris", week_start: "monday") }

    # A new session each time: these examples jump by weeks, past its lifetime.
    def invite
      sign_in_as(user)
      get me_path
      response.parsed_body.at_css(".year-review-invite a")
    end

    def years_listed
      get stats_path
      response.parsed_body.css(".year-review-invite a").map { [ it["href"], it.text.squish ] }
    end

    it "invites from 1 December to 31 January, to the year concerned" do
      user.update!(locale: "en")
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))

      {
        [ 2026, 11, 30 ] => nil, [ 2026, 12, 1 ] => 2026, [ 2026, 12, 31 ] => 2026,
        [ 2027, 1, 1 ] => 2026, [ 2027, 1, 31 ] => 2026, [ 2027, 2, 1 ] => nil, [ 2027, 6, 15 ] => nil
      }.each do |date, year|
        travel_to(Time.zone.local(*date, 12))

        expect([ date, invite&.[]("href") ]).to eq([ date, year && year_review_path(year) ])
      end
      expect(response.parsed_body.at_css(".year-review-invite")).to be_nil
    end

    it "keeps quiet about a year without activities" do
      create_year_workout(user:, sport: running, started_at: Time.utc(2025, 5, 1, 10))
      create_year_workout(user: create(:user), sport: running, started_at: Time.utc(2026, 5, 1, 10))

      expect(invite).to be_nil
    end

    it "opens and closes on the member's own calendar" do
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))

      user.update!(time_zone: "Pacific/Auckland")
      travel_to(Time.utc(2026, 11, 30, 12))
      expect(invite&.[]("href")).to eq(year_review_path(2026))

      user.update!(time_zone: "America/Los_Angeles")
      travel_to(Time.utc(2026, 12, 1, 5))
      expect(invite).to be_nil
      travel_to(Time.utc(2027, 2, 1, 5))
      expect(invite&.[]("href")).to eq(year_review_path(2026))
    end

    it "lists every year with activities on the statistics page, the current one first" do
      user.update!(locale: "en", time_zone: "Europe/Paris")
      # 1 January 2025 in Paris, still 2024 in UTC.
      create_year_workout(user:, sport: running, started_at: Time.utc(2024, 12, 31, 23, 30))
      create_year_workout(user:, sport: running, started_at: Time.utc(2027, 1, 3, 10))
      create_year_workout(user:, sport: running, started_at: Time.utc(2027, 1, 10, 10))
      create_year_workout(user:, sport: running, started_at: Time.utc(2027, 3, 1, 10))
      create_year_workout(user: create(:user), sport: running, started_at: Time.utc(2022, 5, 1, 10))
      sign_in_as(user)

      expect(years_listed).to eq([
        [ year_review_path(2027), "2027 so far" ], [ year_review_path(2025), "2025" ]
      ])
    end

    it "says nothing on the statistics page before the first activity" do
      sign_in_as(user)

      expect(years_listed).to be_empty
      expect(response).to have_http_status(:ok)
    end
  end

  it "writes the brand as the wordmark, named once" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10), contested_metrics: [ "distance" ])
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    lockups = page.css(".year-review__lockup")
    expect(lockups.length).to eq(4)
    lockups.each do |lockup|
      expect(lockup.at_css(".allure-wordmark")["aria-hidden"]).to eq("true")
      expect(lockup.at_css(".allure-wordmark").text).to eq("allure.")
      expect(lockup.css(".visually-hidden").map(&:text)).to eq([ "Allure" ])
    end
    expect(page.css(".year-review__topbar .year-review__lockup").length).to eq(1)
    %w[opening recap].each do |screen|
      expect(page.css("[data-screen='#{screen}'] .year-review__lockup").length).to eq(1)
    end
  end

  it "lets the year's places drift behind the opening, hidden from assistive technology" do
    workout = create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10))
    create(:workout_place_name, workout:, name: "Uriage <b>")
    create(:workout_place_name, workout: create_year_workout(user: create(:user), sport: running,
      started_at: Time.utc(2026, 5, 2, 10)), name: "Elsewhere")
    sign_in_as(user)

    get year_review_path(year: 2026)

    page = response.parsed_body
    places = page.at_css("[data-screen='opening'] [data-year-review-target='places']")
    expect(places["aria-hidden"]).to eq("true")
    expect(places.css(".year-review__place").map(&:text)).to eq([ "Uriage <b>" ])
    expect(places.css("b")).to be_empty
    expect(places.at_css(".year-review__place")["data-weight"].to_f).to eq(1.0)
    expect(page.css(".year-review__place").length).to eq(1)

    WorkoutPlaceName.where(user:).delete_all
    get year_review_path(year: 2026)
    expect(response.parsed_body.at_css("[data-year-review-target='places']")).to be_nil
  end

  it "keeps the podium in rank order, every month's value in text and a wordless flag" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 3, 1, 10), moving_time: 900)
    create_year_workout(user:, sport: cycling, started_at: Time.utc(2026, 4, 1, 10), moving_time: 3_600)
    sign_in_as(user)

    travel_to(Time.zone.local(2026, 6, 30, 12))
    get year_review_path(year: 2026)

    page = response.parsed_body
    expect(page.css(".year-review__podium--count-2 .year-review__podium-item").map { it["data-rank"] }).to eq(%w[1 2])
    expect(page.css(".year-review__podium-rank").map(&:text)).to eq(%w[1 2])
    months = page.css("[data-year-review-target='month']")
    expect(months.length).to eq(12)
    expect(months.map { it["data-future"] }).to eq([ "false" ] * 6 + [ "true" ] * 6)
    expect(months.map { it["data-value"].to_i }.first(4)).to eq([ 0, 0, 900, 3_600 ])
    expect(months.map { it.at_css(".visually-hidden").text }).to all(be_present)
    expect(page.at_css("[data-year-review-target='curve']")["aria-hidden"]).to eq("true")
    expect(page.at_css("[data-year-review-target='summitFlag']").text.squish).to be_empty
  end

  it "describes the month at the peak of the curve, not the one with the most workouts" do
    3.times do |day|
      create_year_workout(user:, sport: running, started_at: Time.utc(2026, 3, day + 1, 10), moving_time: 600)
    end
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 5, 1, 10), moving_time: 7_200,
      distance: 20_000)
    sign_in_as(user)

    get year_review_path(year: 2026, locale: :en)

    page = response.parsed_body
    expect(page.at_css(".year-review__month.is-peak")["data-month"]).to eq("5")
    expect(page.at_css(".year-review__month.is-busiest")["data-month"]).to eq("3")
    expect(page.at_css(".year-review__busiest").text.squish)
      .to eq("Your biggest month was May: 2h in motion, 1 workout, 20.0 km.")
    expect(page.at_css("section[data-screen='opening']")["data-duration"]).to eq("9000")
  end

  it "plots and describes workouts for a year without moving time" do
    create_year_workout(user:, sport: running, started_at: Time.utc(2026, 4, 1, 10), moving_time: 0, distance: 0)
    sign_in_as(user)

    get year_review_path(year: 2026, locale: :en)

    page = response.parsed_body
    expect(page.at_css(".year-review__screen-intro").text).not_to be_empty
    expect(page.at_css("[data-screen='months'] .year-review__screen-intro").text.squish)
      .to eq(I18n.t("year_review.months.workouts", locale: :en))
    expect(page.at_css(".year-review__busiest").text.squish).to eq("Your biggest month was April: 1 workout.")
  end
end
