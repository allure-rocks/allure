# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Guided setup account steps" do
  let(:user) { create(:user) }
  let(:native_agent) do
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 " \
      "(KHTML, like Gecko) Mobile/15E148 Allure iOS/0.1.0 Hotwire Native iOS"
  end

  before do
    allow(Allure::Elevation::Config).to receive(:configured?).and_return(false)
    allow(Allure::Weather::Config).to receive(:enabled?).and_return(false)
    allow(Allure::Assistant::Config).to receive(:enabled?).and_return(false)
    sign_in_as(user)
  end

  describe "preferences" do
    it "renders the shared account fields and time-zone suggestion without leaderboard fields or duplicate ids" do
      get setup_path(step: :preferences)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css("select[name='user[locale]']")).to be_present
      locale_section = page.at_css("section[data-controller='setup-locale']")
      expect(locale_section["data-action"]).to eq("change->setup-locale#submit")
      stay = locale_section.at_css("button[type='submit'][name='stay'][value='1']")
      expect(stay.attribute("hidden")).to be_present
      expect(stay["data-setup-locale-target"]).to eq("submit")
      expect(page.css("h3").map(&:text)).not_to include(I18n.t("settings.appearance.locale_title"))
      expect(page.css("h3.h4").map(&:text)).to include(
        I18n.t("settings.units.system_title"),
        I18n.t("settings.units.time_title"),
        I18n.t("settings.appearance.theme_title")
      )
      expect(page.css("h3.h4").map(&:text)).not_to include(I18n.t("settings.profile.leaderboard_title"))
      expect(page.css("h3.h5")).to be_empty
      expect(page.css("input[name='user[unit_system]']").map { it["value"] }).to eq(User::UNIT_SYSTEMS)
      expect(page.at_css("select[name='user[time_zone]']")).to be_present
      expect(page.at_css("select[name='user[week_start]']")).to be_present
      expect(page.css("input[name='user[theme]']").map { it["value"] }).to eq(User::THEMES)
      expect(page.css("input[name='user[leaderboard_category]']")).to be_empty
      expect(page.text).not_to include(I18n.t("settings.profile.leaderboard_category_privacy"))
      expect(page.css("input[name='user[route_image_theme]'], input[name='user[smooth_tracks]'],
                       select[name='user[track_smoothing_level]']")).to be_empty

      suggestion = page.at_css("[data-time-zone-suggestion-target='suggestion']")
      expect(suggestion.attribute("hidden")).to be_present
      expect(suggestion.at_css("[data-time-zone-suggestion-target='message']").text)
        .to eq(I18n.t("setup.time_zone.detected", zone: "%{zone}"))
      button = suggestion.at_css("button[type='button'][data-action='time-zone-suggestion#use']")
      expect(button.text).to eq(I18n.t("setup.time_zone.use"))
      expect_unique_ids(page)
    end

    it "renders the theme as a live icon selectgroup without a preview" do
      get setup_path(step: :preferences)

      page = response.parsed_body
      group = page.at_css(".form-selectgroup[data-controller='theme']")
      expect(group["data-action"]).to eq("change->theme#choose")
      expect(group["data-theme-persist-url-value"]).to eq(settings_appearance_path)
      expect(group["data-theme-current-value"]).to eq(user.theme)

      radios = group.css("input[type='radio'][name='user[theme]']")
      expect(radios.map { it["value"] }).to eq(User::THEMES)
      expect(radios.map { it["class"] }).to all(include("form-selectgroup-input"))
      { "light" => "sun", "dark" => "moon" }.each do |theme, icon|
        radio = radios.find { it["value"] == theme }
        label = radio.ancestors("label").first
        expect(label.at_css(".form-selectgroup-label i.ti-#{icon}")["aria-hidden"]).to eq("true")
        expect(label.text.strip).to eq(I18n.t("settings.appearance.themes.#{theme}"))
      end
      expect(page.css(".setup-preview, [data-setup-preview-field]")).to be_empty
    end

    it "keeps the original theme radios on the appearance settings page" do
      get settings_appearance_path

      expect(response).to have_http_status(:ok)
      form = response.parsed_body.at_css("form[action='#{settings_appearance_path}']")
      radios = form.css("input[type='radio'][name='user[theme]']")
      expect(radios.map { it["value"] }).to eq(User::THEMES)
      expect(radios.map { it["class"] }).to all(include("form-check-input"))
      expect(radios.map { it.ancestors("label").first["class"] }).to all(include("form-check"))
      expect(form.at_css(".form-selectgroup")).to be_nil
    end

    it "saves valid preferences and redirects to sports with 303" do
      patch setup_path, params: { step: :preferences, user: { locale: "en", unit_system: "imperial",
                                                               time_zone: "America/New_York", week_start: "sunday",
                                                               theme: "dark" } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :sports))
      expect(user.reload).to have_attributes(locale: "en", unit_system: "imperial", time_zone: "America/New_York",
                                             week_start: "sunday", theme: "dark")
    end

    it "does not change the leaderboard category from the preferences step" do
      user.update!(leaderboard_category: "men")

      patch setup_path, params: { step: :preferences, user: { leaderboard_category: "women" } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :sports))
      expect(user.reload.leaderboard_category).to eq("men")
    end

    it "renders a time-zone validation error with 422 and saves nothing" do
      patch setup_path, params: { step: :preferences, user: { time_zone: "Not/A_Zone" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.at_css(".alert-danger[role='alert'] a[href='#user_time_zone']")).to be_present
      expect(user.reload.time_zone).to eq("Europe/Paris")
    end

    it "hides and refuses the theme field for the companion" do
      get setup_path(step: :preferences), headers: { "User-Agent" => native_agent }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.css("input[name='user[theme]']")).to be_empty

      patch setup_path, params: { step: :preferences, user: { locale: "en", theme: "dark" } },
            headers: { "User-Agent" => native_agent }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :sports))
      expect(user.reload).to have_attributes(locale: "en", theme: "light")
    end
  end

  describe "sports" do
    before do
      User::SPORT_DEFAULT_KEYS.each_key { |slug| catalog_sport(slug) }
      catalog_sport("cycling_road")
      catalog_sport("running_virtual")
      catalog_sport("trail")
      catalog_sport("hiking")
    end

    it "renders simple sport selects with one didactic hint per sport and the leaderboard fields" do
      get setup_path(step: :sports)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.css("h3.h4").map(&:text)).to include(
        I18n.t("settings.sports.card_title"),
        I18n.t("settings.profile.leaderboard_title")
      )
      User::SPORT_DEFAULT_KEYS.each do |generic_slug, attribute|
        generic = Sport.find_by!(slug: generic_slug)
        expected_sports = Sport.alphabetical(Sport.where(slug: Sport::DEFAULT_TARGET_SLUGS.fetch(generic_slug)))
        select = page.at_css("select[name='user[#{attribute}_id]']")

        expect(select).to be_present
        expect(page.css("input[type='radio'][name='user[#{attribute}_id]']")).to be_empty
        expect(select.css("option").map { |option| option["value"] }).to eq(expected_sports.map { |sport| sport.id.to_s })
        expect(select.at_css("option[selected]")["value"]).to eq(generic.id.to_s)
        hints = select.parent.css("small.form-text")
        expect(hints.length).to eq(1)
        expect(hints.sole.text.strip).to eq(I18n.t("setup.sports.hint", sport: generic.translated_name))
      end
      expect(page.css(".form-selectgroup-boxes, .sport-tile")).to be_empty
      expect(page.css("input[name='user[count_game_distance]']")).to be_empty
      expect(page.css("input[name='user[leaderboard_category]']").map { it["value"] }).to eq(User::LEADERBOARD_CATEGORIES)
      expect(page.text).to include(I18n.t("settings.profile.leaderboard_category_privacy"))
      expect_unique_ids(page)
    end

    it "keeps the expert hints on the ordinary sports settings page" do
      get settings_sports_path

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      User::SPORT_DEFAULT_KEYS.each do |generic_slug, attribute|
        generic = Sport.find_by!(slug: generic_slug)
        select = page.at_css("select[name='user[#{attribute}_id]']")
        expect(select).to be_present
        expect(select.parent.at_css("small.form-text").text.strip)
          .to eq(I18n.t("settings.sports.hint", sport: generic.translated_name))
      end
    end

    it "saves valid defaults and leaderboard category, ignores game distance, and redirects to privacy zones with 303" do
      road = catalog_sport("cycling_road")

      patch setup_path, params: { step: :sports, user: { default_cycling_sport_id: road.id,
                                                          leaderboard_category: "women", count_game_distance: "1" } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :privacy_zones))
      expect(user.reload.default_cycling_sport).to eq(road)
      expect(user.leaderboard_category).to eq("women")
      expect(user.count_game_distance).to be(false)
    end

    it "renders a default-sport validation error with 422 and saves nothing" do
      rowing = catalog_sport("rowing")

      patch setup_path, params: { step: :sports, user: { default_cycling_sport_id: rowing.id } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.at_css(".alert-danger[role='alert'] a[href='#user_default_cycling_sport_id']"))
        .to be_present
      expect(user.reload.default_cycling_sport).to be_nil
    end
  end

  describe "sharing" do
    it "renders the privacy panel before both audiences and discoverability with unique ids" do
      get setup_path(step: :sharing)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css("h3.h4").text).to eq(I18n.t("settings.profile.sharing.title"))
      expect(page.at_css("select[name='user[profile_statistics_audience]']")).to be_present
      expect(page.at_css("select[name='user[profile_records_audience]']")).to be_present
      expect(page.css("input[name='user[discoverable]']").map { it["value"] }).to eq(User::DISCOVERABILITY)
      expect(page.text).to include(
        I18n.t("settings.profile.sharing.privacy"),
        I18n.t("settings.profile.discoverability.hint")
      )
      ordered = page.css("#profile-sharing-privacy, select[name='user[profile_statistics_audience]']")
      expect(ordered.first["id"]).to eq("profile-sharing-privacy")
      expect(ordered.last["name"]).to eq("user[profile_statistics_audience]")
      expect(page.css(".setup-preview, [data-setup-preview-field]")).to be_empty
      expect_unique_ids(page)
    end

    it "keeps the ordinary profile settings panel after the sharing choices" do
      get settings_profile_path

      expect(response).to have_http_status(:ok)
      ordered = response.parsed_body.css("#profile-sharing-privacy, select[name='user[profile_statistics_audience]']")
      expect(ordered.first["name"]).to eq("user[profile_statistics_audience]")
      expect(ordered.last["id"]).to eq("profile-sharing-privacy")
    end

    it "saves valid sharing choices and redirects to notifications with 303" do
      patch setup_path, params: { step: :sharing, user: { profile_statistics_audience: "followers",
                                                           profile_records_audience: "members", discoverable: "members" } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :notifications))
      expect(user.reload).to have_attributes(profile_statistics_audience: "followers",
                                             profile_records_audience: "members", discoverable: "members")
    end

    it "renders an audience validation error with 422 and saves nothing" do
      patch setup_path, params: { step: :sharing, user: { profile_statistics_audience: "public",
                                                           profile_records_audience: "followers", discoverable: "members" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.at_css(".alert-danger[role='alert'] a[href='#user_profile_statistics_audience']"))
        .to be_present
      expect(user.reload).to have_attributes(profile_statistics_audience: "none",
                                             profile_records_audience: "none", discoverable: "none")
    end
  end

  def expect_unique_ids(page)
    duplicate_ids = page.css("[id]").map { |element| element["id"] }.tally.select { |_id, count| count > 1 }.keys
    expect(duplicate_ids).to be_empty
  end
end
