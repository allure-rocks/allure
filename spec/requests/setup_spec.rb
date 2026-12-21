# frozen_string_literal: true

require "rails_helper"

# Guided setup: the one-time offer, step availability and saving, inline zone
# creation, and the re-run entries (docs/dev/SETUP.md).
RSpec.describe "Guided setup" do
  let(:user) { create(:user) }
  let(:native_agent) do
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 " \
      "(KHTML, like Gecko) Mobile/15E148 Allure iOS/0.1.0 Hotwire Native iOS"
  end

  before do
    allow(Allure::Elevation::Config).to receive(:configured?).and_return(false)
    allow(Allure::Weather::Config).to receive(:enabled?).and_return(false)
    allow(Allure::Assistant::Config).to receive(:enabled?).and_return(false)
    allow(Allure::Demo).to receive(:shared_account?).and_return(false)
    sign_in_as(user)
  end

  describe "the one-time offer" do
    let(:user) { create(:user, :setup_pending) }

    %w[me feed workouts segments people].each do |landing|
      it "redirects #{landing} once and stamps the account" do
        get public_send(:"#{landing}_path")

        expect(response).to redirect_to(setup_path)
        expect(user.reload.setup_prompted_at).to be_present

        get public_send(:"#{landing}_path")
        expect(response).to have_http_status(:ok)
      end
    end

    it "keeps the existing flash across the redirect" do
      post setup_privacy_zones_path, params: {
        privacy_zone: { name: "Maison", latitude: "45.0", longitude: "6.4", radius_meters: "150" }
      }
      notice = I18n.t("setup.flash.zone_created")

      get me_path

      expect(response).to redirect_to(setup_path)
      expect(flash[:notice]).to eq(notice)
      follow_redirect!
      expect(response.body).to include(notice)
    end

    it "does not consume the offer for a Turbo Frame" do
      get workouts_path, headers: { "Turbo-Frame" => "workouts" }

      expect(response).to have_http_status(:ok)
      expect(user.reload.setup_prompted_at).to be_nil
    end

    %w[X-Sec-Purpose Sec-Purpose Purpose].each do |header|
      it "does not consume the offer for #{header} prefetch" do
        get workouts_path, headers: { header => "prefetch" }

        expect(response).to have_http_status(:ok)
        expect(user.reload.setup_prompted_at).to be_nil
      end
    end

    it "does not consume the offer for XHR" do
      get workouts_path, headers: { "X-Requested-With" => "XMLHttpRequest" }

      expect(response).to have_http_status(:ok)
      expect(user.reload.setup_prompted_at).to be_nil
    end

    it "does not consume the offer for a non-GET request" do
      post me_path

      expect(response).not_to redirect_to(setup_path)
      expect(user.reload.setup_prompted_at).to be_nil
    end

    it "does not consume the offer for a demo shared account" do
      allow(Allure::Demo).to receive(:shared_account?).with(user).and_return(true)

      get me_path

      expect(response).to have_http_status(:ok)
      expect(user.reload.setup_prompted_at).to be_nil
    end

    it "still offers the setup to the companion" do
      get me_path, headers: { "User-Agent" => native_agent }

      expect(response).to redirect_to(setup_path)
      expect(user.reload.setup_prompted_at).to be_present
    end
  end

  it "does not offer the setup again to a stamped account" do
    get me_path

    expect(response).to have_http_status(:ok)
  end

  describe "the wizard pages" do
    it "renders the welcome bullets, duration, and actions without a steps list" do
      get setup_path

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css(".allure-page-header__parent")).to be_nil
      expect(page.at_css(".setup-welcome__brand svg.display-1")).to be_present
      expect(page.at_css(".card > .card-body > h2").text)
        .to eq(I18n.t("setup.show.heading", name: user.display_name))
      expect(page.text).to include(I18n.t("setup.show.intro"), I18n.t("setup.show.menu_hint"))
      expect(page.at_css("section[aria-labelledby='setup-steps-title']")).to be_nil

      bullets = page.css(".setup-welcome__bullets li")
      expect(bullets.map { |item| item.text.strip }).to eq(
        %i[private privacy_zones editable].map { |key| I18n.t("setup.show.bullets.#{key}") }
      )
      bullets.each do |bullet|
        expect(bullet.at_css("i.ti-check")["aria-hidden"]).to eq("true")
      end
      duration = page.at_css(".setup-welcome__duration")
      expect(duration.text.strip).to eq(I18n.t("setup.show.duration"))
      expect(duration.at_css("i.ti-clock")["aria-hidden"]).to eq("true")

      actions = page.at_css(".setup-welcome__actions")
      expect(actions["class"]).to include("setup-actions")
      start = actions.at_css("a.btn-primary[href='#{setup_path(step: :preferences)}']")
      later = actions.at_css("a.btn-outline-secondary[href='#{me_path}']")
      expect(start.text.strip).to eq(I18n.t("setup.show.start"))
      expect(later.text.strip).to eq(I18n.t("setup.show.later"))
      # DOM order matches the visual secondary → primary order and Tab order.
      expect(actions.element_children.to_a).to eq([ later, start ])
    end

    it "falls back to the username in the welcome heading" do
      user.update!(display_name: nil)

      get setup_path

      expect(response.parsed_body.at_css(".card > .card-body > h2").text)
        .to eq(I18n.t("setup.show.heading", name: user.username))
    end

    it "uses the standalone dialog layout in a browser without the application chrome" do
      get setup_path(step: :sports)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css("main#main-content.setup-backdrop")).to be_present
      expect(page.at_css(".setup-dialog")).to be_present
      expect(page.at_css("header.navbar")).to be_nil
      expect(page.at_css("#primary-menu")).to be_nil
      expect(page.at_css("footer.footer")).to be_nil
      expect(page.at_css("nav.bottom-bar")).to be_nil
      expect(page.at_css("a.skip-to-content[href='#main-content']")).to be_present
      expect(page.at_css("#toasts")).to be_present
      expect(page.at_css("#unsaved-changes-modal")).to be_present
      expect(page.at_css("#release-notes-modal")).to be_nil
    end

    it "keeps the application layout and the same dialog content in the companion" do
      get setup_path(step: :sports), headers: { "User-Agent" => native_agent }

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css(".setup-backdrop")).to be_nil
      expect(page.at_css(".page-wrapper")).to be_present
      expect(page.at_css("header.navbar")).to be_present
      expect(page.at_css(".setup-dialog")).to be_present
      expect(page.at_css(".setup-dialog__title").text).to eq(I18n.t("setup.title"))
    end

    it "links Back only when a previous available step exists" do
      get setup_path
      expect(response.parsed_body.at_css(".setup-dialog__back-link")).to be_nil

      get setup_path(step: :preferences)
      expect(response.parsed_body.at_css(".setup-dialog__back-link")).to be_nil

      get setup_path(step: :sports)
      back = response.parsed_body.at_css(".setup-dialog__back-link")
      expect(back["href"]).to eq(setup_path(step: :preferences))
      expect(back.text).to include(I18n.t("setup.dialog.back"))

      get setup_path(step: :done)
      back = response.parsed_body.at_css(".setup-dialog__back-link")
      expect(back["href"]).to eq(setup_path(step: :notifications))
    end

    it "links the dialog close control to the account with its accessible label" do
      get setup_path(step: :preferences)

      close = response.parsed_body.at_css("a.setup-dialog__close-link")
      expect(close["href"]).to eq(me_path)
      expect(close["aria-label"]).to eq(I18n.t("setup.dialog.close"))
    end

    it "marks the current step and counts only available steps" do
      get setup_path(step: :preferences)

      expect(response).to have_http_status(:ok)
      nav = response.parsed_body.at_css("nav[aria-label='#{I18n.t("setup.progress.label")}']")
      expect(nav.css("ol.steps.steps-counter > li.step-item").length).to eq(5)
      expect(nav.at_css("li.step-item.active")).to be_present
      expect(nav.at_css("[aria-current='step']")["href"]).to eq(setup_path(step: :preferences))
      expect(nav.css(".step-item.text-nowrap")).to be_empty
      expect(nav.css(".step-item a > span.visually-hidden").length).to eq(5)
      position = nav.at_css("p.visually-hidden")
      expect(position.text).to eq(I18n.t("setup.progress.current", current: 1, total: 5,
                                                                     name: I18n.t("setup.steps.preferences.title")))
      expect(nav.at_css("p.fw-medium")).to be_nil
    end

    it "right-aligns the wizard footer with the secondary first in markup" do
      get setup_path(step: :preferences)

      footer = response.parsed_body.at_css(".setup-step__footer")
      expect(footer["class"]).to include("setup-actions")
      primary = footer.at_css("input.btn-primary[type='submit']")
      secondary = footer.at_css("a.btn-outline-secondary[href='#{setup_path(step: :sports)}']")
      expect(primary["value"]).to eq(I18n.t("setup.actions.save_and_continue"))
      expect(secondary.text.strip).to eq(I18n.t("setup.actions.skip_step"))
      expect(footer.element_children.to_a).to eq([ secondary, primary ])
    end

    it "redirects an unknown step to the welcome" do
      get setup_path(step: :unknown)

      expect(response).to redirect_to(setup_path)
    end

    it "redirects the enrichments step while no provider is configured" do
      get setup_path(step: :enrichments)

      expect(response).to redirect_to(setup_path)
    end

    it "includes enrichments when one provider is configured" do
      allow(Allure::Elevation::Config).to receive(:configured?).and_return(true)

      get setup_path(step: :enrichments)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css("nav[aria-label='#{I18n.t("setup.progress.label")}'] ol").css("li").length).to eq(6)
      expect(SetupController::STEP_EMBLEMS[:enrichments]).to eq("wand")
      expect(page.at_css(".setup-step__emblem i.ti-wand")).to be_present
      expect(page.at_css(".setup-step__emblem i.ti-mountain")).to be_nil
    end

    SetupController::STEP_EMBLEMS.each do |step, glyph|
      it "renders the #{step} emblem and its wrapper heading" do
        allow(Allure::Elevation::Config).to receive(:configured?).and_return(true)

        get setup_path(step:)

        expect(response).to have_http_status(:ok)
        page = response.parsed_body
        emblem = page.at_css(".setup-step__emblem")
        expect(emblem["aria-hidden"]).to eq("true")
        expect(emblem.at_css("i.ti-#{glyph}")["aria-hidden"]).to eq("true")
        expect(page.at_css("h2#setup-step-title").text).to eq(I18n.t("setup.steps.#{step}.title"))
        expect(page.text).to include(I18n.t("setup.steps.#{step}.intro"))
      end
    end

    it "uses a secondary skip without zones and a primary Continue with a zone" do
      get setup_path(step: :privacy_zones)

      footer = response.parsed_body.at_css(".setup-step__footer")
      skip = footer.at_css("a.btn-outline-secondary[href='#{setup_path(step: :sharing)}']")
      expect(skip.text.strip).to eq(I18n.t("setup.actions.skip_step"))
      expect(footer.at_css("a.btn-primary")).to be_nil
      expect(footer["class"]).to include("setup-actions")

      create(:privacy_zone, user:)
      get setup_path(step: :privacy_zones)

      footer = response.parsed_body.at_css(".setup-step__footer")
      continue = footer.at_css("a.btn-primary[href='#{setup_path(step: :sharing)}']")
      expect(continue.text.strip).to eq(I18n.t("setup.actions.continue"))
      expect(footer.at_css("a.btn-outline-secondary")).to be_nil
      expect(footer["class"]).to include("setup-actions")
    end

    it "leaves release notes unopened on setup and auto-shows them on the next page" do
      user.update_column(:release_notes_seen_version, nil)

      get setup_path
      expect(response.parsed_body.at_css("#release-notes-modal")).to be_nil

      get me_path
      expect(response.body).to include('data-release-notes-auto-show-value="true"')
    end
  end

  describe "saving steps" do
    it "advances when optional preference fields are omitted" do
      patch setup_path, params: { step: :preferences }

      expect(response).to redirect_to(setup_path(step: :sports))
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to be_nil
    end

    it "saves preferences, redirects with 303, and renders the next page in the new locale" do
      patch setup_path, params: { step: :preferences, user: { locale: "en", unit_system: "imperial",
                                                               time_zone: "America/New_York", week_start: "sunday",
                                                               theme: "dark" } }

      expect(response).to redirect_to(setup_path(step: :sports))
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to be_nil
      expect(user.reload).to have_attributes(locale: "en", unit_system: "imperial", time_zone: "America/New_York",
                                             week_start: "sunday", theme: "dark")

      follow_redirect!
      expect(response.parsed_body.at_css("html")["lang"]).to eq("en")
      expect(response.parsed_body.at_css("h1").text).to eq(I18n.t("setup.title", locale: :en))
    end

    it "stays on the same step and renders it in the new locale when stay is submitted" do
      patch setup_path, params: { step: :preferences, stay: "1", user: { locale: "en" } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :preferences))
      expect(user.reload.locale).to eq("en")

      follow_redirect!
      page = response.parsed_body
      expect(page.at_css("html")["lang"]).to eq("en")
      expect(page.at_css("h1").text).to eq(I18n.t("setup.title", locale: :en))
      expect(page.at_css("h2#setup-step-title").text).to eq(I18n.t("setup.steps.preferences.title", locale: :en))
    end

    it "focuses the step heading when the form has no errors" do
      get setup_path(step: :preferences)

      heading = response.parsed_body.at_css("h2#setup-step-title")
      expect(heading["tabindex"]).to eq("-1")
      expect(heading["autofocus"]).to be_present
    end

    it "renders preference validation errors with 422 and leaves focus to the summary" do
      patch setup_path, params: { step: :preferences, user: { time_zone: "Not/A_Zone" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.time_zone).to eq("Europe/Paris")
      page = response.parsed_body
      expect(page.at_css("[role='alert'][autofocus]")).to be_present
      expect(page.at_css("h2#setup-step-title")["autofocus"]).to be_nil
    end

    it "does not permit theme changes from the companion" do
      patch setup_path, params: { step: :preferences, user: { theme: "dark" } }, headers: { "User-Agent" => native_agent }

      expect(response).to redirect_to(setup_path(step: :sports))
      expect(user.reload.theme).to eq("light")
    end

    it "saves sport defaults without permitting count_game_distance" do
      sport = catalog_sport("cycling_road")

      patch setup_path, params: { step: :sports, user: { default_cycling_sport_id: sport.id, count_game_distance: "1" } }

      expect(response).to redirect_to(setup_path(step: :privacy_zones))
      expect(user.reload.default_cycling_sport).to eq(sport)
      expect(user.count_game_distance).to be(false)
    end

    it "enqueues the elevation backfill and refuses unconfigured enrichment keys" do
      allow(Allure::Elevation::Config).to receive(:configured?).and_return(true)

      patch setup_path, params: { step: :enrichments, user: { elevation_enrichment_enabled: "1",
                                                               weather_enrichment_enabled: "1", ai_enabled: "1" } }

      expect(response).to redirect_to(setup_path(step: :privacy_zones))
      expect(user.reload).to have_attributes(elevation_enrichment_enabled: true, weather_enrichment_enabled: false, ai_enabled: false)
      expect(Segments::BackfillTerrainElevationJob).to have_been_enqueued.with(user_id: user.id)
    end

    it "advances the privacy-zones step without requiring account params" do
      patch setup_path, params: { step: :privacy_zones }

      expect(response).to redirect_to(setup_path(step: :sharing))
    end

    it "saves public profile sharing" do
      patch setup_path, params: { step: :sharing, user: { profile_statistics_audience: "followers",
                                                           profile_records_audience: "members", discoverable: "members" } }

      expect(response).to redirect_to(setup_path(step: :notifications))
      expect(user.reload).to have_attributes(profile_statistics_audience: "followers", profile_records_audience: "members",
                                             discoverable: "members")
    end

    it "saves notification switches without together_detection_enabled" do
      user.update!(together_detection_enabled: false)

      patch setup_path, params: { step: :notifications, user: { notify_comments: "0", together_detection_enabled: "1" } }

      expect(response).to redirect_to(setup_path(step: :done))
      expect(user.reload.notify_comments).to be(false)
      expect(user.together_detection_enabled).to be(false)
    end
  end

  describe "privacy zone creation" do
    let(:zone_params) do
      { name: "Maison", latitude: "45.0", longitude: "6.4", radius_meters: "150" }
    end

    it "creates an active zone and returns to the step" do
      expect {
        post setup_privacy_zones_path, params: { privacy_zone: zone_params }
      }.to change(user.privacy_zones, :count).by(1)

      expect(response).to redirect_to(setup_path(step: :privacy_zones))
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to eq(I18n.t("setup.flash.zone_created"))
      expect(user.privacy_zones.sole).to have_attributes(active: true, radius_meters: 150)
    end

    it "renders the step with 422 for an invalid zone" do
      expect {
        post setup_privacy_zones_path, params: { privacy_zone: zone_params.merge(radius_meters: "0") }
      }.not_to change(PrivacyZone, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(I18n.t("setup.steps.privacy_zones.title"))
    end
  end

  describe "done and re-run entries" do
    it "keeps one Settings reminder and links it to the settings hub" do
      get setup_path(step: :done)

      page = response.parsed_body
      actions = page.at_css(".setup-done__actions")
      expect(actions["class"]).to include("setup-actions")
      # The done screen has one forward action by contract, so there is no pair to reverse.
      expect(actions.element_children.to_a).to eq([ actions.at_css("a.btn-primary") ])
      paragraphs = page.css(".card > .card-body > p")
      expect(paragraphs.map { |paragraph| paragraph.text.strip }).to eq([
        I18n.t("setup.done.body"),
        I18n.t("setup.done.settings_reminder_html", settings: I18n.t("navigation.settings"))
      ])
      settings_link = paragraphs.last.at_css("a")
      expect(settings_link["href"]).to eq(settings_path)
      expect(settings_link.text).to eq(I18n.t("navigation.settings"))
    end

    it "links to import when the account has no workout" do
      get setup_path(step: :done)

      expect(response).to have_http_status(:ok)
      import = response.parsed_body.css(".card a.btn-primary").find { |link| link["href"] == new_workout_import_path }
      expect(import.text.strip).to eq(I18n.t("setup.done.import"))
    end

    it "links to the personal hub when the account has a workout" do
      create(:workout, user:)

      get setup_path(step: :done)

      links = response.parsed_body.css(".card a.btn-primary")
      expect(links.map { |link| link["href"] }).to eq([ me_path ])
      expect(links.sole.text.strip).to eq(I18n.t("setup.done.go_to_me"))
    end

    it "links the account menu and the settings hub extra, not the settings navigation" do
      get settings_path

      page = response.parsed_body
      entry = page.at_css("[data-bridge-item='setup']")
      expect(entry["href"]).to eq(setup_path)
      expect(entry.text.strip).to eq(I18n.t("navigation.setup"))
      expect(entry.at_css("i")).to be_nil
      expect(page.at_css("a.btn[href='#{setup_path}']")).to be_present
      expect(page.css(".settings-nav a[href='#{setup_path}']")).to be_empty
    end
  end

  it "reserves the setup username" do
    account = build(:user, username: "setup")

    expect(account).not_to be_valid
    expect(account.errors[:username]).to be_present
  end
end
