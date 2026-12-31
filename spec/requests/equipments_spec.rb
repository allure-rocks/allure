# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Equipments" do
  let(:user) { create(:user) }
  let(:equipment_type) { create(:equipment_type) }

  def sign_in_as(u = user)
    post session_path, params: { email_address: u.email_address, password: "allure-test-password" }
  end

  def get_equipment_page(path)
    get path
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def expect_equipment_header(page, subject:, locale:, parent: nil, parent_path: nil)
    header = page.at_css(".page-header .allure-page-header")
    expect(header).to be_present
    expect(header.at_css("h1.page-title").text).to eq(subject)
    expect(page.at_css("head > title").text).to eq(
      [ subject, parent, I18n.t("app.name", locale:) ].compact.join(" · ")
    )
    return header unless parent

    link = header.at_css(".allure-page-header__parent")
    expect(link.text.strip).to eq(parent)
    expect(link["href"]).to eq(parent_path)
    header
  end

  it "requires authentication" do
    get equipments_path

    expect(response).to redirect_to(new_session_path)
  end

  it "lists only the current user's equipment" do
    own = create(:equipment, user:, label: "Road bike")
    create(:equipment, label: "Hidden bike")
    sign_in_as

    get equipments_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(own.label)
    expect(response.body).not_to include("Hidden bike")
  end

  it "adds a plus and a brand-tinted type tile to equipment screens" do
    type = EquipmentType.find_by!(slug: "bike")
    equipment = create(:equipment, user:, equipment_type: type, label: "Road bike")
    sign_in_as

    get equipments_path
    page = response.parsed_body
    expect(page.at_css(".allure-page-header__actions .ti-plus")).to be_present
    expect(page.at_css(".equipment-type-tile")).to be_present
    card_body = page.at_css(".card-body.allure-touch-row")
    expect(card_body.at_css(".d-flex > .equipment-type-tile")).to be_present
    expect(card_body.at_css(".flex-fill.min-w-0 > h2.text-truncate")).to be_present
    expect(card_body.at_css(".flex-fill.min-w-0").text).to include(
      "Road bike", I18n.t("equipment_types.#{type.slug}", default: type.label)
    )

    get equipment_path(equipment)
    expect(response.parsed_body.at_css(".allure-page-header__title .equipment-type-tile")).to be_present
  end

  it "uses the default tile for an unknown equipment type" do
    type = create(:equipment_type, slug: "unknown", label: "Unknown")
    equipment = create(:equipment, user:, equipment_type: type)
    sign_in_as

    get equipment_path(equipment)

    expect(response.parsed_body.at_css(".allure-page-header__title .equipment-type-tile .ti-package")).to be_present
  end

  it "shows the empty state with no equipment" do
    sign_in_as

    get equipments_path

    expect(response.body).to include(I18n.t("equipments.index.empty_title"))
  end

  it "shows an owned item with totals and attached workouts, and 404s others" do
    equipment = create(:equipment, user:, equipment_type:, label: "Road bike")
    other = create(:equipment, label: "Hidden bike")
    sign_in_as

    get equipment_path(equipment)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Road bike", I18n.t("equipments.totals.distance"))

    get equipment_path(other)
    expect(response).to have_http_status(:not_found)
  end

  it "creates with valid attributes" do
    sign_in_as

    expect do
      post equipments_path, params: { equipment: { label: "Gravel bike", description: "For mixed surfaces",
        equipment_type_id: equipment_type.id, is_active: "1" } }
    end.to change(Equipment, :count).by(1)

    expect(response).to redirect_to(equipments_path)
    expect(Equipment.last).to have_attributes(label: "Gravel bike", user:, equipment_type:)
  end

  it "rejects invalid attributes with unprocessable content" do
    sign_in_as

    post equipments_path, params: { equipment: { label: "", equipment_type_id: equipment_type.id } }

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "marks invalid fields and ties their messages to them" do
    sign_in_as

    post equipments_path, params: { equipment: { label: "", equipment_type_id: "" } }

    expect(response).to have_http_status(:unprocessable_content)
    page = response.parsed_body
    label = page.at_css("input[name='equipment[label]']")
    type = page.at_css("select[name='equipment[equipment_type_id]']")
    expect(label["class"]).to include("is-invalid")
    expect(type["class"]).to include("is-invalid")
    expect(label["aria-invalid"]).to eq("true")
    expect(type["aria-invalid"]).to eq("true")
    expect(label["aria-describedby"]).to include("equipment_label_error")
    expect(type["aria-describedby"]).to include("equipment_equipment_type_id_error")
    expect(page.at_css("#equipment_label_error").text).to eq("Nom est obligatoire")
    expect(page.at_css("#equipment_equipment_type_id_error").text).to eq("Type doit être choisi")
    summary = page.at_css("form .alert-danger")
    expect(summary.text).to include("Nom est obligatoire", "Type doit être choisi")
    expect(summary.text).not_to include("au moins 1 caractère")
    expect(summary.key?("autofocus")).to be(true)
    expect(summary.at_css("a[href='#equipment_label']")).to be_present
    expect(summary.at_css("a[href='#equipment_equipment_type_id']")).to be_present
    expect(summary.css("li").size).to eq(2)
  end

  it "updates owned items and 404s others" do
    equipment = create(:equipment, user:)
    other = create(:equipment)
    sign_in_as

    patch equipment_path(equipment), params: { equipment: { label: "Renamed" } }
    expect(response).to redirect_to(equipment_path(equipment))
    expect(equipment.reload.label).to eq("Renamed")

    patch equipment_path(other), params: { equipment: { label: "Stolen" } }
    expect(response).to have_http_status(:not_found)
  end

  it "destroys owned items without deleting workouts" do
    equipment = create(:equipment, user:)
    workout = create(:workout, user:)
    Equipments::Totals.sync(workout, [ equipment.id ])
    other = create(:equipment)
    sign_in_as

    expect { delete equipment_path(equipment) }.to change(Equipment, :count).by(-1)

    expect(response).to redirect_to(equipments_path)
    expect(Workout.exists?(workout.id)).to be(true)
    expect(workout.reload.equipment_ids).to be_empty

    expect { delete equipment_path(other) }.not_to change(Equipment, :count)
  end

  it "refreshes drifted totals" do
    equipment = create(:equipment, user:)
    workout = create(:workout, user:, distance: 1000, moving_time: 600, duration: 700, pause_time: 100)
    Equipments::Totals.sync(workout, [ equipment.id ])
    equipment.update_columns(total_distance: 1, total_workouts: 99)
    sign_in_as

    post refresh_equipment_path(equipment)

    expect(response).to redirect_to(equipment_path(equipment))
    expect(equipment.reload).to have_attributes(total_distance: 1000, total_workouts: 1)
  end

  it "404s refresh on another user's item" do
    other = create(:equipment)
    sign_in_as

    post refresh_equipment_path(other)

    expect(response).to have_http_status(:not_found)
  end

  describe "shared page headers" do
    it "renders localized titles, parents and labels on all four pages" do
      label = "Road & rider's bike"
      equipment = create(:equipment, user:, equipment_type:, label:,
                         total_distance: 1_240_000, total_workouts: 38)
      sign_in_as

      User::LOCALES.each do |locale|
        user.update!(locale:)

        header = expect_equipment_header(get_equipment_page(equipments_path),
                                         subject: I18n.t("equipments.index.title", locale:), locale:)
        expect(header.at_css(".allure-page-header__actions > a.btn-primary").text.squish).to eq(
          I18n.t("equipments.index.new_button", locale:)
        )

        expect_equipment_header(get_equipment_page(new_equipment_path),
                                subject: I18n.t("equipments.new.title", locale:), locale:,
                                parent: I18n.t("equipments.index.title", locale:), parent_path: equipments_path)

        expect_equipment_header(get_equipment_page(edit_equipment_path(equipment)),
                                subject: I18n.t("equipments.edit.title", locale:), locale:,
                                parent: label, parent_path: equipment_path(equipment))

        header = expect_equipment_header(get_equipment_page(equipment_path(equipment)), subject: label, locale:)
        expect(header.at_css(".allure-page-header__context").text.strip).to eq(
          I18n.t("equipment_types.#{equipment_type.slug}", default: equipment_type.label, locale:)
        )
        expect(header.at_css(".allure-page-header__actions > a").text).to eq(
          I18n.t("equipments.actions.edit", locale:)
        )
        expect(header.at_css(".allure-page-header__overflow > button")["aria-label"]).to eq(
          I18n.t("common.more_actions", locale:)
        )
        distance = I18n.with_locale(locale) do
          ApplicationController.helpers.format_distance(equipment.total_distance, unit_system: user.unit_system)
        end
        expect(header.at_css(".allure-page-header__metadata").text.strip).to eq(
          "#{distance} · #{I18n.t("equipments.index.workouts", count: equipment.total_workouts, locale:)}"
        )
      end
    end

    it "keeps show action order, HTTP verbs and confirmation data in the overflow" do
      equipment = create(:equipment, user:, equipment_type:)
      sign_in_as
      locale = user.locale
      header = get_equipment_page(equipment_path(equipment)).at_css(".page-header .allure-page-header")
      actions = header.at_css(".allure-page-header__actions")

      expect(actions.at_css("a.btn-outline-secondary")["href"]).to eq(edit_equipment_path(equipment))
      expect(actions.at_css(".allure-page-header__overflow:last-child")).to be_present
      menu = header.at_css(".allure-page-header__overflow .dropdown-menu")
      expect(menu.element_children.map(&:name)).to eq(%w[form div form])
      expect(menu.at_css(".dropdown-divider")).to be_present

      refresh = menu.at_css("form[action='#{refresh_equipment_path(equipment)}']")
      expect(refresh).to be_present
      expect(refresh["method"]).to eq("post")
      expect(refresh.at_css("input[name='_method']")).to be_nil
      expect(refresh.at_css("button.dropdown-item").text).to eq(I18n.t("equipments.refresh.submit", locale:))

      delete_form = menu.at_css("form[action='#{equipment_path(equipment)}']:last-child")
      expect(delete_form).to be_present
      expect(delete_form["method"]).to eq("post")
      expect(delete_form.at_css("input[name='_method']")["value"]).to eq("delete")
      expect(delete_form.at_css("button.dropdown-item.text-danger").text).to eq(I18n.t("equipments.actions.delete", locale:))
      %w[title body verb].each do |attribute|
        expect(delete_form["data-confirm-#{attribute}"]).to eq(I18n.t("equipments.actions.confirm.#{attribute}", locale:))
      end
      expect(header.css(".btn-outline-danger, .btn-danger")).to be_empty
    end

    it "keeps the persisted parent and invalid form after a failed edit" do
      label = "Original & rider's bike"
      equipment = create(:equipment, user:, equipment_type:, label:)
      sign_in_as
      locale = user.locale

      patch equipment_path(equipment), params: { equipment: { label: "", description: "Unsaved description" } }

      expect(response).to have_http_status(:unprocessable_content)
      page = response.parsed_body
      expect_equipment_header(page, subject: I18n.t("equipments.edit.title", locale:), locale:,
                              parent: label, parent_path: equipment_path(equipment))
      expect(page.at_css("input[name='equipment[label]']")["value"]).to eq("")
      expect(page.at_css("textarea[name='equipment[description]']").text).to eq("Unsaved description")
      expect(page.at_css("form .alert-danger[data-unsaved-changes='forced']")).to be_present
    end

    it "places the inactive badge in its own header row" do
      equipment = create(:equipment, :inactive, user:, equipment_type:, label: "Inactive rider's gear")
      sign_in_as

      header = get_equipment_page(equipment_path(equipment)).at_css(".page-header .allure-page-header")
      badge = header.at_css(".allure-page-header__badges > .badge")
      expect(badge).to be_present
      expect(badge.text.strip).to eq(I18n.t("equipments.index.inactive", locale: user.locale))
    end
  end
end
