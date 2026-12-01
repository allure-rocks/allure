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
