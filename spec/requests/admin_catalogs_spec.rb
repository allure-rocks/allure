# frozen_string_literal: true

require "rails_helper"

# Course catalogs in the operator console (docs/dev/CATALOGS.md §6).
RSpec.describe "Admin catalogs" do
  let(:operator) { create(:user, :with_totp, username: "operator") }
  let(:member) { create(:user) }

  around do |example|
    previous = ENV["INSTANCE_OPERATOR_USERNAME"]
    ENV["INSTANCE_OPERATOR_USERNAME"] = "operator"
    example.run
  ensure
    previous.nil? ? ENV.delete("INSTANCE_OPERATOR_USERNAME") : ENV["INSTANCE_OPERATOR_USERNAME"] = previous
  end

  let(:gpx) do
    Rack::Test::UploadedFile.new(StringIO.new(<<~GPX), "application/gpx+xml", original_filename: "climbs.gpx")
      <?xml version="1.0" encoding="UTF-8"?>
      <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>Col de la Croix</name><trkseg>
          <trkpt lat="45.0710" lon="6.4074"><ele>100</ele></trkpt>
          <trkpt lat="45.0728" lon="6.4092"><ele>112</ele></trkpt>
        </trkseg></trk>
      </gpx>
    GPX
  end

  it "answers 404 to a member and changes nothing" do
    catalog = create(:course_catalog, active: false)
    sign_in_as(member)

    get admin_catalogs_path
    expect(response).to have_http_status(:not_found)

    post admin_enable_catalog_path(catalog)
    expect(response).to have_http_status(:not_found)
    expect(catalog.reload.active).to be(false)
    expect(AdminEvent.count).to eq(0)
  end

  describe "as the operator" do
    before { sign_in_as(operator) }

    it "creates a local catalog with a stable key and audits it" do
      post admin_catalogs_path, params: { course_catalog: { name: "Cols du club", platform: "" } }

      catalog = CourseCatalog.sole
      expect(response).to redirect_to(admin_catalog_path(catalog))
      expect(catalog).to have_attributes(key: "cols_du_club", source: "local", platform: nil, active: false)
      expect(AdminEvent.last).to have_attributes(action: "catalog_created", subject: catalog)
    end

    it "previews an import without writing, then applies it on confirmation" do
      catalog = create(:course_catalog, active: false)

      post admin_catalog_import_path(catalog), params: { file: gpx }

      expect(response).to redirect_to(%r{/admin/catalogs/#{catalog.key}/import/preview\?blob=})
      expect(catalog.segments).to be_empty
      follow_redirect!

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Col de la Croix", I18n.t("admin.catalogs.import.statuses.new"))
      token = response.body[/name="blob" value="([^"]+)"/, 1]

      post admin_confirm_catalog_import_path(catalog),
           params: { blob: token, courses: { "0" => { include: "1", name: "Croix", kind: "segment", sport: "" } } }

      expect(response).to redirect_to(admin_catalog_path(catalog))
      expect(catalog.segments.sole).to have_attributes(name: "Croix", catalog_key: "col-de-la-croix", visibility: "public")
      expect(AdminEvent.last).to have_attributes(action: "catalog_imported")
      expect(flash[:notice]).to eq(
        I18n.t("admin.catalogs.import.flash.applied",
          summary: I18n.t("admin.catalogs.import.flash.parts.created.one"))
      )

      post admin_catalog_import_path(catalog), params: { file: gpx }
      follow_redirect!
      token = response.body[/name="blob" value="([^"]+)"/, 1]

      post admin_confirm_catalog_import_path(catalog),
           params: { blob: token, courses: { "0" => { include: "1", name: "Croix", kind: "segment", sport: "" } } }

      expect(flash[:notice]).to eq(I18n.t("admin.catalogs.import.flash.nothing_new"))
    end

    it "refuses a confirmation whose preview expired or was forged" do
      catalog = create(:course_catalog)

      post admin_confirm_catalog_import_path(catalog), params: { blob: "forged" }

      expect(response).to redirect_to(admin_catalog_path(catalog))
      expect(flash[:alert]).to eq(I18n.t("admin.catalogs.import.errors.expired"))
    end

    it "enables a catalog and backfills it" do
      catalog = create(:course_catalog, active: false)
      allow(Catalogs::BackfillJob).to receive(:perform_later)

      post admin_enable_catalog_path(catalog)

      expect(catalog.reload.active).to be(true)
      expect(Catalogs::BackfillJob).to have_received(:perform_later).with(catalog)
      expect(AdminEvent.last).to have_attributes(action: "catalog_enabled")
    end

    it "only switches a bundled catalog on or off" do
      catalog = create(:course_catalog, :zwift)

      get admin_edit_catalog_path(catalog)
      expect(response).to have_http_status(:not_found)

      delete admin_catalog_path(catalog)
      expect(response).to have_http_status(:not_found)

      post admin_catalog_import_path(catalog), params: { file: gpx }
      expect(response).to have_http_status(:not_found)
    end

    it "uses shared catalog headers with parent links and menu-only deletion" do
      catalog = create(:course_catalog, active: true, attribution: "Club data")
      course = create(:catalog_course, catalog:, name: "Col listed")

      get admin_catalogs_path
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css(".allure-page-header__context").text).to eq(I18n.t("admin.pretitle"))
      expect(header.at_css(".allure-page-header__actions > a[href='#{admin_new_catalog_path}']")["class"])
        .to include("btn-primary")

      get admin_catalog_path(catalog)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(catalog.name)
      expect(header.at_css("h1.page-title").text).not_to include(I18n.t("admin.catalogs.states.enabled"))
      expect(header.at_css(".allure-page-header__badges")).to be_present
      expect(header.at_css(".allure-page-header__metadata").text)
        .to include(I18n.t("admin.catalogs.sources.local"), "Club data")
      parent = header.at_css(".allure-page-header__parent")
      expect(parent["href"]).to eq(admin_catalogs_path)
      expect(parent.at_css("span").text).to eq(I18n.t("admin.catalogs.title"))
      actions = header.at_css(".allure-page-header__actions")
      expect(actions.at_css("form[action='#{admin_disable_catalog_path(catalog)}'] button")["class"])
        .to include("btn-outline-secondary")
      edit = actions.at_css("a[href='#{admin_edit_catalog_path(catalog)}']")
      expect(edit["class"]).to include("btn-outline-secondary", "d-none", "d-md-inline-flex")
      expect(actions.element_children.map { |child| child["action"] }).not_to include(admin_catalog_path(catalog))
      expect(actions.at_css("a.btn-ghost-secondary")).to be_nil
      menu = header.at_css(".allure-page-header__overflow .dropdown-menu")
      expect(menu.at_css("a.dropdown-item.d-md-none[href='#{admin_edit_catalog_path(catalog)}']")).to be_present
      deletion = menu.element_children.last
      expect(deletion["action"]).to eq(admin_catalog_path(catalog))
      expect(deletion["data-confirm-title"]).to eq(I18n.t("admin.catalogs.delete_confirm.title"))
      expect(deletion.at_css("button")["class"]).to include("dropdown-item", "text-danger")

      catalog.update!(active: false)
      get admin_catalog_path(catalog)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      enable = header.at_css(".allure-page-header__actions > form:first-child button")
      expect(enable["class"]).to include("btn-primary")
    end

    it "uses catalog parents on new, edit, course edit and import preview" do
      catalog = create(:course_catalog)
      course = create(:catalog_course, catalog:, name: "Course parent")

      get admin_new_catalog_path
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css(".allure-page-header__parent")["href"]).to eq(admin_catalogs_path)

      get admin_edit_catalog_path(catalog)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(I18n.t("admin.catalogs.edit"))
      expect(header.at_css(".allure-page-header__parent")["href"]).to eq(admin_catalog_path(catalog))
      expect(header.at_css(".allure-page-header__parent span").text).to eq(catalog.name)

      get admin_edit_catalog_course_path(catalog, course)
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(course.name)
      expect(header.at_css(".allure-page-header__parent")["href"]).to eq(admin_catalog_path(catalog))
      expect(response.parsed_body.at_css("title").text)
        .to start_with("#{course.name} · #{catalog.name} · ")

      post admin_catalog_import_path(catalog), params: { file: gpx }
      follow_redirect!
      header = response.parsed_body.at_css(".page-header .allure-page-header")
      expect(header.at_css("h1.page-title").text).to eq(I18n.t("admin.catalogs.import.preview_title"))
      expect(header.at_css(".allure-page-header__parent")["href"]).to eq(admin_catalog_path(catalog))
    end

    it "edits and removes a local course" do
      course = create(:catalog_course, name: "Old")

      patch admin_catalog_course_path(course.catalog, course), params: { segment: { name: "New", kind: "segment", sport_id: "" } }
      expect(course.reload.name).to eq("New")

      delete admin_catalog_course_path(course.catalog, course)
      expect(Segment.exists?(course.id)).to be(false)
      expect(AdminEvent.pluck(:action)).to include("catalog_course_updated", "catalog_course_removed")
    end

    it "deletes a local catalog and records the counts" do
      course = create(:catalog_course)

      delete admin_catalog_path(course.catalog)

      expect(CourseCatalog.exists?(course.catalog_id)).to be(false)
      expect(AdminEvent.last).to have_attributes(action: "catalog_deleted")
      expect(AdminEvent.last.metadata).to include("courses" => 1, "efforts" => 0)
    end

    it "lists and shows the catalogs" do
      course = create(:catalog_course, name: "Col listed")

      get admin_catalogs_path
      expect(response.body).to include(course.catalog.name)

      get admin_catalog_path(course.catalog)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Col listed")
    end
  end
end
