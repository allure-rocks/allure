# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Guided setup privacy zones step" do
  let(:user) { create(:user) }
  let(:other_user) { create(:user) }
  let(:step_path) { setup_path(step: :privacy_zones) }
  let(:valid_params) do
    { name: "Maison", latitude: "45.0", longitude: "6.4", radius_meters: "150" }
  end

  before do
    allow(Allure::Elevation::Config).to receive(:configured?).and_return(false)
    allow(Allure::Weather::Config).to receive(:enabled?).and_return(false)
    allow(Allure::Assistant::Config).to receive(:enabled?).and_return(false)
    sign_in_as(user)
  end

  describe "GET /setup?step=privacy_zones" do
    it "shows the warning and an open, prefilled form without a manage link" do
      get step_path

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      panel = page.at_css(".alert-info[role='note']")
      expect(panel.text).to include(I18n.t("privacy_zones.panel"))
      expect(panel.at_css("a[href='#{help_topic_path("privacy-zones")}']")).to be_present

      warning = page.at_css(".alert.alert-warning[role='note']")
      expect(warning.text).to include(I18n.t("setup.privacy_zones.no_zone_warning"))
      expect(warning.at_css("i.ti-alert-triangle[aria-hidden='true']")).to be_present

      form = page.at_css("form[action='#{setup_privacy_zones_path}']")
      expect(form["method"]).to eq("post")
      expect(form["data-controller"]).to eq("zone-picker")
      expect(form["data-zone-picker-focus-search-value"]).to eq("false")
      expect(form.ancestors("details")).to be_empty
      expect(form.css(".card").length).to eq(1)
      expect(form.text).to include(I18n.t("setup.privacy_zones.place_hint"))
      expect(form.at_css("[data-zone-picker-target='map']")).to be_present
      expect(form.at_css("#privacy_zone_name")["value"]).to eq(I18n.t("setup.privacy_zones.default_name"))
      expect(form.at_css("#privacy_zone_radius_meters")["value"]).to eq("100")
      expect(form.at_css("[data-zone-picker-target='radiusRange']")["value"]).to eq("100")
      expect(form.at_css("#privacy_zone_active")).to be_nil
      expect(form.css("#privacy_zone_radius_meters, #privacy_zone_name, #privacy_zone_latitude").map { it["id"] })
        .to eq(%w[privacy_zone_radius_meters privacy_zone_name privacy_zone_latitude])

      coordinates = form.at_css("details#privacy_zone_coordinates")
      expect(coordinates.at_css("summary").text).to eq(I18n.t("setup.privacy_zones.coordinates_toggle"))
      expect(coordinates.attribute("open")).to be_nil
      expect(coordinates.at_css("#privacy_zone_latitude")).to be_present
      expect(coordinates.at_css("#privacy_zone_longitude")).to be_present

      submit = form.at_css("input[type='submit']")
      expect(submit["value"]).to eq(I18n.t("setup.privacy_zones.add"))
      expect(submit.parent["class"]).to include("card-footer", "text-end")
      expect(page.at_css("a[href='#{privacy_zones_path}']")).to be_nil

      skip_link = page.at_css(".setup-step__footer > a[href='#{setup_path(step: :sharing)}']")
      expect(skip_link.text.strip).to eq(I18n.t("setup.actions.skip_step"))
    end

    it "lists the account's zones above a collapsed add-another disclosure" do
      create(:privacy_zone, user:, name: "Maison", radius_meters: 1_250, active: true)
      create(:privacy_zone, user:, name: "Bureau", radius_meters: 250, active: false)

      get step_path

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      items = page.css("#setup-privacy-zones-list > li")
      expect(items.length).to eq(2)
      expect(items[0].text).to include("Maison")
      expect(items[0].text).to include("#{ActionController::Base.helpers.number_with_delimiter(1_250)} m")
      expect(items[1].text).to include("Bureau", "250 m")
      expect(items.css("i.ti-circle-check[aria-hidden='true']").length).to eq(2)
      expect(items.css("a")).to be_empty
      expect(page.css("table.card-table")).to be_empty
      expect(page.at_css(".alert.alert-warning")).to be_nil

      disclosure = page.at_css("details#setup-privacy-zone-form-disclosure")
      expect(disclosure.at_css("summary").text).to eq(I18n.t("setup.privacy_zones.add_another"))
      expect(disclosure.attribute("open")).to be_nil
      form = disclosure.at_css("form[action='#{setup_privacy_zones_path}']")
      expect(form).to be_present
      expect(page.at_css("a[href='#{privacy_zones_path}']")).to be_nil

      forward = page.at_css(".setup-step__footer > a[href='#{setup_path(step: :sharing)}']")
      expect(forward.text.strip).to eq(I18n.t("setup.actions.continue"))
    end

    it "never lists another user's zones" do
      create(:privacy_zone, user: other_user, name: "Other private place")

      get step_path

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(response.body).not_to include("Other private place")
      expect(page.at_css(".alert.alert-warning[role='note']")).to be_present
      expect(page.at_css("form[action='#{setup_privacy_zones_path}']").ancestors("details")).to be_empty
    end
  end

  describe "POST /setup/privacy-zones" do
    it "creates an active zone for the current user only and redirects with the flash" do
      other_zone = create(:privacy_zone, user: other_user)

      expect do
        post setup_privacy_zones_path, params: {
          privacy_zone: valid_params.merge(active: "0", user_id: other_user.id)
        }
      end.to change(PrivacyZone, :count).by(1)

      zone = user.privacy_zones.sole
      expect(zone).to have_attributes(
        name: "Maison", latitude: 45.0, longitude: 6.4, radius_meters: 150, active: true
      )
      expect(other_user.privacy_zones.reload).to contain_exactly(other_zone)
      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(step_path)
      expect(flash[:notice]).to eq(I18n.t("setup.flash.zone_created"))
    end

    it "renders errors with 422 and creates nothing when the radius is out of range" do
      expect do
        post setup_privacy_zones_path, params: { privacy_zone: valid_params.merge(radius_meters: "0") }
      end.not_to change(PrivacyZone, :count)

      expect(response).to have_http_status(:unprocessable_content)
      page = response.parsed_body
      expect(page.at_css(".alert-danger[role='alert'][data-unsaved-changes='forced']")).to be_present
      expect(page.at_css(".alert-danger a[href='#privacy_zone_radius_meters']")).to be_present
      expect(page.at_css("#privacy_zone_radius_meters")["value"]).to eq("0")
      expect(page.at_css("details#privacy_zone_coordinates").attribute("open")).to be_nil
    end

    it "opens the form and coordinates disclosures with coordinate errors" do
      create(:privacy_zone, user:, name: "Zone existante")

      expect do
        post setup_privacy_zones_path, params: {
          privacy_zone: valid_params.merge(latitude: "", longitude: "")
        }
      end.not_to change(PrivacyZone, :count)

      expect(response).to have_http_status(:unprocessable_content)
      page = response.parsed_body
      expect(page.at_css(".alert-danger[role='alert']")).to be_present
      expect(page.at_css(".alert-danger a[href='#privacy_zone_latitude']")).to be_present
      expect(page.at_css(".alert-danger a[href='#privacy_zone_longitude']")).to be_present
      expect(page.at_css("details#setup-privacy-zone-form-disclosure").attribute("open")).to be_present
      expect(page.at_css("details#privacy_zone_coordinates").attribute("open")).to be_present
    end
  end
end
