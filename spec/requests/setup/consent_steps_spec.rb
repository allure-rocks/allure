# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Guided setup consent steps" do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  describe "enrichments" do
    it "renders every feature and disables unavailable ones without their consent copy" do
      with_env(
        "ELEVATION_BASE_URL" => "https://elevation.test",
        "WEATHER_ENABLED" => nil,
        "AI_BASE_URL" => nil,
        "AI_MODEL" => nil
      ) do
        get setup_path(step: :enrichments)

        expect(response).to have_http_status(:ok)
        page = response.parsed_body
        expect(page.text).to include(I18n.t("setup.enrichments.intro_note"))
        expect(page.css("section.setup-consent.card.card-sm").length).to eq(3)
        expect(page.css("section.setup-consent").map { |section| section["data-enrichment"] })
          .to eq(%w[elevation weather assistant])

        elevation = checkbox_for(page, :elevation_enrichment_enabled)
        weather = checkbox_for(page, :weather_enrichment_enabled)
        assistant = checkbox_for(page, :ai_enabled)
        description = checkbox_for(page, :ai_summary_with_description)
        expect(elevation).to be_present
        expect(elevation["disabled"]).to be_nil
        expect(weather["disabled"]).to eq("disabled")
        expect(assistant["disabled"]).to eq("disabled")
        expect(description["disabled"]).to eq("disabled")

        unavailable = page.css("section.setup-consent:has([data-enrichment-unavailable])")
        expect(unavailable.map { |section| section["data-enrichment"] }).to eq(%w[weather assistant])
        expect(page.css("[data-enrichment-unavailable]").length).to eq(2)
        expect(page.text.scan(I18n.t("setup.enrichments.unavailable")).length).to eq(2)
        expect(page.text).to include(
          I18n.t("settings.elevation.privacy", provider: "https://elevation.test"),
          I18n.t("settings.elevation.segments_privacy")
        )
        expect(page.text).not_to include(
          I18n.t("settings.weather.privacy"),
          I18n.t("assistant.notice"),
          I18n.t("settings.assistant.layout.hint")
        )
      end
    end

    it "renders every configured feature with its settings subheading" do
      user.update!(ai_enabled: true)

      with_env(
        "ELEVATION_BASE_URL" => "https://elevation.test",
        "WEATHER_ENABLED" => "true",
        "AI_BASE_URL" => AssistantHelpers::BASE_URL,
        "AI_MODEL" => AssistantHelpers::MODEL
      ) do
        get setup_path(step: :enrichments)

        expect(response).to have_http_status(:ok)
        page = response.parsed_body
        expect(page.text).to include(I18n.t("setup.enrichments.intro_note"))
        expect(checkbox_for(page, :elevation_enrichment_enabled)["disabled"]).to be_nil
        expect(checkbox_for(page, :weather_enrichment_enabled)["disabled"]).to be_nil
        expect(checkbox_for(page, :ai_enabled)["disabled"]).to be_nil
        expect(checkbox_for(page, :ai_summary_with_description)["disabled"]).to be_nil
        expect(page.css("section.setup-consent").map { |section| section["data-enrichment"] })
          .to eq(%w[elevation weather assistant])
        expect(page.css("[data-enrichment-unavailable]")).to be_empty
        expect(page.css("h3.h4").map(&:text)).to include(
          I18n.t("settings.elevation.enrichment_title"),
          I18n.t("settings.weather.enrichment_title"),
          I18n.t("settings.assistant.summary_title")
        )
        expect(page.css("section.setup-consent.card.card-sm").length).to eq(3)
        expect(page.css(".setup-consent .ti-mountain").length).to eq(1)
        expect(page.css(".setup-consent .ti-cloud").length).to eq(1)
        expect(page.css(".setup-consent .ti-sparkles").length).to eq(1)
        expect(page.css("h3.h5")).to be_empty
        expect(page.text).to include(
          I18n.t("settings.elevation.privacy", provider: "https://elevation.test"),
          I18n.t("settings.weather.privacy"),
          I18n.t("assistant.notice")
        )
        expect(page.text).not_to include(I18n.t("settings.assistant.privacy"))
        expect(page.css("#assistant-layout-hint").length).to eq(1)
      end
    end

    it "shows the description switch before enabling the assistant and omits unavailable provider copy" do
      user.update!(ai_enabled: false, ai_summary_with_description: false)

      with_env(
        "ELEVATION_BASE_URL" => nil,
        "WEATHER_ENABLED" => nil,
        "AI_BASE_URL" => AssistantHelpers::BASE_URL,
        "AI_MODEL" => AssistantHelpers::MODEL
      ) do
        get setup_path(step: :enrichments)

        expect(response).to have_http_status(:ok)
        page = response.parsed_body
        expect(checkbox_for(page, :ai_enabled)["disabled"]).to be_nil
        expect(checkbox_for(page, :ai_summary_with_description)["disabled"]).to be_nil
        expect(checkbox_for(page, :elevation_enrichment_enabled)["disabled"]).to eq("disabled")
        expect(checkbox_for(page, :weather_enrichment_enabled)["disabled"]).to eq("disabled")
        expect(page.at_css("#assistant-layout-hint")).to be_present
        expect(page.css("section.setup-consent").length).to eq(3)
        expect(page.css("section.setup-consent:has([data-enrichment-unavailable])").map { |section| section["data-enrichment"] })
          .to eq(%w[elevation weather])
        expect(page.text).to include(I18n.t("assistant.notice"), I18n.t("settings.assistant.layout.hint"))
        expect(page.text).not_to include(
          I18n.t("settings.elevation.privacy", provider: ""),
          I18n.t("settings.elevation.segments_privacy"),
          I18n.t("settings.weather.privacy")
        )
      end
    end

    it "saves both assistant switches together" do
      with_env(
        "ELEVATION_BASE_URL" => nil,
        "WEATHER_ENABLED" => nil,
        "AI_BASE_URL" => AssistantHelpers::BASE_URL,
        "AI_MODEL" => AssistantHelpers::MODEL
      ) do
        patch setup_path, params: {
          step: :enrichments,
          user: { ai_enabled: "1", ai_summary_with_description: "1" }
        }
      end

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :privacy_zones))
      expect(user.reload.ai_enabled).to be(true)
      expect(user.ai_summary_with_description).to be(true)
    end

    it "saves elevation consent and enqueues the terrain backfill" do
      with_env(
        "ELEVATION_BASE_URL" => "https://elevation.test",
        "WEATHER_ENABLED" => nil,
        "AI_BASE_URL" => nil,
        "AI_MODEL" => nil
      ) do
        expect {
          patch setup_path, params: { step: :enrichments, user: { elevation_enrichment_enabled: "1" } }
        }.to have_enqueued_job(Segments::BackfillTerrainElevationJob).with(user_id: user.id)
      end

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :privacy_zones))
      expect(user.reload.elevation_enrichment_enabled).to be(true)
    end

    it "ignores weather consent while weather is disabled" do
      with_env(
        "ELEVATION_BASE_URL" => "https://elevation.test",
        "WEATHER_ENABLED" => nil,
        "AI_BASE_URL" => nil,
        "AI_MODEL" => nil
      ) do
        patch setup_path, params: { step: :enrichments, user: { weather_enrichment_enabled: "1" } }
      end

      expect(response).to have_http_status(:see_other)
      expect(user.reload.weather_enrichment_enabled).to be(false)
    end
  end

  describe "notifications" do
    before do
      allow(Allure::RemoteImports::Config).to receive(:any_enabled?).and_return(false)
    end

    it "renders three headed groups without together detection or the push card" do
      get setup_path(step: :notifications)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expected_groups = {
        "follows" => %i[notify_follow_requests notify_follow_accepted],
        "interactions" => %i[notify_reactions notify_comments notify_participation_requests notify_participation_confirmed],
        "publications" => %i[notify_publication_activated notify_auto_published notify_auto_publication_failed]
      }
      sections = page.css("section[data-notification-group]")
      expect(sections.map { |section| section["data-notification-group"] }).to eq(expected_groups.keys)
      expect(sections.map { |section| section.at_css("h3.h4").text.strip }).to eq(
        expected_groups.keys.map { |group| I18n.t("setup.notifications.groups.#{group}") }
      )
      sections.each do |section|
        group = section["data-notification-group"]
        expect(section.css("input[type='checkbox']").map { |input| input["name"] }).to eq(
          expected_groups.fetch(group).map { |key| "user[#{key}]" }
        )
      end
      expect(page.css("input[name='user[together_detection_enabled]']")).to be_empty
      expect(page.text).not_to include(I18n.t("settings.notifications.together_detection_label"))
      expect(page.at_css("#push-settings")).to be_nil
      expect(page.css(".list-group").length).to eq(3)
      expect(page.css(".list-group > .list-group-item").length).to eq(
        page.css(".list-group input[type='checkbox']").length
      )
    end

    it "keeps import-connection and webhook switches conditional in the publications group" do
      get setup_path(step: :notifications)
      expect(checkbox_for(response.parsed_body, :notify_import_connections)).to be_nil
      expect(checkbox_for(response.parsed_body, :notify_webhooks)).to be_nil

      create(:import_connection, user:)
      user.webhook_endpoints.create!(url: "https://hooks.example.com/", events: [ "*" ])
      get setup_path(step: :notifications)

      page = response.parsed_body
      publications = page.at_css("section[data-notification-group='publications']")
      expect(publications.at_css("input[name='user[notify_import_connections]']")).to be_present
      expect(publications.at_css("input[name='user[notify_webhooks]']")).to be_present
      expect(page.at_css("section[data-notification-group='follows'] input[name='user[notify_import_connections]']")).to be_nil
      expect(page.at_css("section[data-notification-group='interactions'] input[name='user[notify_webhooks]']")).to be_nil
    end

    it "keeps the ordinary notifications settings ungrouped and in their original order" do
      get settings_notifications_path

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expected_keys = %i[notify_follow_requests notify_follow_accepted notify_publication_activated
                         notify_auto_published notify_auto_publication_failed notify_reactions notify_comments
                         notify_participation_requests notify_participation_confirmed together_detection_enabled]
      expect(page.css("input[type='checkbox']").map { |input| input["name"] }).to eq(
        expected_keys.map { |key| "user[#{key}]" }
      )
      form = page.at_css("form[action='#{settings_notifications_path}']")
      expect(form.css("[data-notification-group], .list-group")).to be_empty
      expect(form.css("h3.h4").map(&:text)).not_to include(
        I18n.t("setup.notifications.groups.follows"),
        I18n.t("setup.notifications.groups.interactions"),
        I18n.t("setup.notifications.groups.publications")
      )
    end

    it "saves a switched-off notification and redirects to the next step" do
      user.update!(notify_comments: true)

      patch setup_path, params: { step: :notifications, user: { notify_comments: "0" } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :done))
      expect(user.reload.notify_comments).to be(false)
    end

    it "ignores together detection submitted to the wizard" do
      user.update!(together_detection_enabled: true)

      patch setup_path, params: { step: :notifications, user: { together_detection_enabled: "0" } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(setup_path(step: :done))
      expect(user.reload.together_detection_enabled).to be(true)
    end
  end

  def checkbox_for(page, key)
    page.at_css(%(input[type="checkbox"][name="user[#{key}]"]))
  end

  def with_env(values)
    previous = values.to_h { |key, _value| [ key, ENV[key] ] }
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end
