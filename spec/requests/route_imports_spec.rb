# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Member planned-route imports" do
  let(:user) { create(:user) }
  let(:sport) { catalog_sport("cycling") }

  before do
    sport
    sign_in_as(user)
  end

  def upload(content = gpx, filename: "planned.gpx")
    Rack::Test::UploadedFile.new(StringIO.new(content), "application/gpx+xml", original_filename: filename)
  end

  def gpx(extra = "")
    <<~GPX
      <?xml version="1.0" encoding="UTF-8"?>
      <gpx version="1.1" creator="spec" xmlns="http://www.topografix.com/GPX/1/1">
        <trk>
          <name>Col de la Croix</name>
          <trkseg>
            <trkpt lat="45.0710" lon="6.4074"><ele>100</ele></trkpt>
            <trkpt lat="45.0728" lon="6.4092"><ele>112</ele></trkpt>
          </trkseg>
        </trk>
        #{extra}
      </gpx>
    GPX
  end

  def preview_token
    response.body[/name="blob" value="([^"]+)"/, 1]
  end

  it "associates the visible file label with the upload input" do
    get new_route_import_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('for="route-import-file"', 'id="route-import-file"')
  end

  it "shows the import action on Mes parcours and requires authentication" do
    get segments_path(tab: "mine")
    expect(response.body).to include(new_route_import_path)

    delete session_path
    get new_route_import_path
    expect(response).to redirect_to(new_session_path)
  end

  it "uses Mes parcours as the parent on the form and preview" do
    get new_route_import_path

    header = response.parsed_body.at_css(".page-header .allure-page-header")
    expect(header.at_css("h1.page-title").text).to eq(I18n.t("route_imports.new.title"))
    expect(header.at_css(".page-pretitle")).to be_nil
    parent = header.at_css(".allure-page-header__parent")
    expect(parent["href"]).to eq(segments_path(tab: "mine"))
    expect(parent.at_css("span").text).to eq(I18n.t("segments.index.tabs.mine"))

    post route_imports_path, params: { file: upload }
    follow_redirect!

    header = response.parsed_body.at_css(".page-header .allure-page-header")
    expect(header.at_css("h1.page-title").text).to eq(I18n.t("route_imports.preview.title"))
    expect(header.at_css(".page-pretitle")).to be_nil
    expect(header.at_css(".allure-page-header__parent")["href"]).to eq(segments_path(tab: "mine"))
    expect(response.parsed_body.at_css("title").text)
      .to start_with("#{I18n.t("route_imports.preview.title")} · #{I18n.t("segments.index.tabs.mine")} · ")
  end

  it "previews without writing, then creates the confirmed private route" do
    post route_imports_path, params: { file: upload }

    expect(response).to redirect_to(%r{/route_imports/preview\?blob=})
    expect(user.segments).to be_empty
    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Col de la Croix", I18n.t("route_imports.preview.statuses.new"))

    post confirm_route_imports_path, params: {
      blob: preview_token,
      courses: { "0" => { include: "1", name: "Croix planifiée", sport: "cycling" } }
    }

    expect(response).to redirect_to(segments_path(tab: "mine", type: "route"))
    route = user.segments.sole
    expect(route).to have_attributes(name: "Croix planifiée", kind: "route", visibility: "private",
                                     source_workout: nil, sport: sport)
    expect(route.import_key).to be_present
    expect(route.import_digest).to be_present
    expect(flash[:notice]).to eq(
      I18n.t("route_imports.confirm.success",
        summary: I18n.t("route_imports.confirm.parts.created.one"))
    )
  end

  it "gives each new course one field of each kind, with its labels" do
    extra = "<rte><name>Boucle du lac</name><rtept lat=\"45.1\" lon=\"6.5\"/><rtept lat=\"45.11\" lon=\"6.51\"/></rte>"
    post route_imports_path, params: { file: upload(gpx(extra)) }
    follow_redirect!

    page = response.parsed_body
    [ 0, 1 ].each do |index|
      expect(page.css("input[name='courses[#{index}][name]']").size).to eq(1)
      expect(page.css("select[name='courses[#{index}][sport]']").size).to eq(1)
      expect(page.css("input[type='checkbox'][name='courses[#{index}][include]']").size).to eq(1)
      expect(page.at_css("label[for='route_import_name_#{index}']")).to be_present
      expect(page.at_css("label[for='route_import_sport_#{index}']")).to be_present
    end
  end

  it "shows an existing course's sport by name, not its code" do
    catalog_sport("cycling_road")
    geojson = {
      type: "Feature",
      properties: { name: "Route du lac", sport: "cycling_road" },
      geometry: { type: "LineString", coordinates: [ [ 6.4, 45.0 ], [ 6.41, 45.01 ] ] }
    }.to_json
    course = Allure::Courses::FileReader.read(StringIO.new(geojson), filename: "route.geojson").courses.first
    Segments::PlannedRouteImporter.new(user:, course:).call
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(geojson), filename: "route.geojson", content_type: "application/geo+json",
      metadata: { user_id: user.id }
    )

    get preview_route_imports_path(blob: blob.signed_id(purpose: RouteImportsController::BLOB_PURPOSE, expires_in: 1.day))

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("route_imports.preview.statuses.existing"))
    sport_block = response.parsed_body.at_css(".allure-route-preview__sport")
    expect(sport_block.text).to include(I18n.t("sports.cycling_road"))
    expect(sport_block.text).not_to include("cycling_road")
  end

  it "previews every track and skips an existing geometry on a repeated import" do
    extra = "<rte><name>Boucle du lac</name><rtept lat=\"45.1\" lon=\"6.5\"/><rtept lat=\"45.11\" lon=\"6.51\"/></rte>"
    post route_imports_path, params: { file: upload(gpx(extra)) }
    follow_redirect!
    expect(response.body).to include("Col de la Croix", "Boucle du lac")

    post confirm_route_imports_path, params: {
      blob: preview_token,
      courses: {
        "0" => { include: "1", name: "Col de la Croix", sport: "cycling" },
        "1" => { include: "1", name: "Boucle du lac", sport: "" }
      }
    }
    expect(user.segments.count).to eq(2)
    expect(flash[:notice]).to eq(
      I18n.t("route_imports.confirm.success",
        summary: I18n.t("route_imports.confirm.parts.created.other", count: 2))
    )

    post route_imports_path, params: { file: upload(gpx(extra)) }
    follow_redirect!
    expect(response.body).to include(I18n.t("route_imports.preview.statuses.existing"))
    post confirm_route_imports_path, params: {
      blob: preview_token,
      courses: { "0" => { include: "1" }, "1" => { include: "1" } }
    }
    expect(user.segments.count).to eq(2)
    expect(flash[:notice]).to eq(I18n.t("route_imports.confirm.nothing_new", count: 2))
  end

  it "names a new route and an existing one separately" do
    extra = "<rte><name>Boucle du lac</name><rtept lat=\"45.1\" lon=\"6.5\"/><rtept lat=\"45.11\" lon=\"6.51\"/></rte>"
    courses = Allure::Courses::FileReader.read(StringIO.new(gpx(extra)), filename: "planned.gpx").courses
    Segments::PlannedRouteImporter.new(user:, course: courses.first).call

    post route_imports_path, params: { file: upload(gpx(extra)) }
    follow_redirect!

    post confirm_route_imports_path, params: {
      blob: preview_token,
      courses: {
        "0" => { include: "1", name: "Col de la Croix", sport: "cycling" },
        "1" => { include: "1", name: "Boucle du lac", sport: "" }
      }
    }

    summary = [
      I18n.t("route_imports.confirm.parts.created.one"),
      I18n.t("route_imports.confirm.parts.unchanged.one")
    ].join(", ")
    expect(flash[:notice]).to eq(I18n.t("route_imports.confirm.success", summary:))
    expect(user.segments.count).to eq(2)
  end

  it "refuses an unreadable file or a track with a gap before storing an import" do
    multi_part = gpx.sub("</trkseg>", "</trkseg><trkseg><trkpt lat=\"45.02\" lon=\"6.02\"/><trkpt lat=\"45.03\" lon=\"6.03\"/></trkseg>")

    post route_imports_path, params: { file: upload(multi_part) }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(I18n.t("route_imports.reasons.multiple_parts"))
    expect(user.segments).to be_empty

    post route_imports_path, params: { file: upload("not a GPX") }
    expect(response).to have_http_status(:unprocessable_content)
    expect(user.segments).to be_empty

    post route_imports_path, params: { file: upload({ type: "LineString", coordinates: [ [ 6, 45 ], [ 6.1, 45.1 ] ] }.to_json, filename: "route.geojson") }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(I18n.t("route_imports.errors.not_gpx"))
    expect(user.segments).to be_empty
  end

  it "refuses a forged preview and a preview belonging to another account" do
    post confirm_route_imports_path, params: { blob: "forged" }
    expect(response).to redirect_to(new_route_import_path)
    expect(flash[:alert]).to eq(I18n.t("route_imports.errors.expired"))

    post route_imports_path, params: { file: upload }
    follow_redirect!
    token = preview_token
    delete session_path
    sign_in_as(create(:user))

    get preview_route_imports_path(blob: token)
    expect(response).to redirect_to(new_route_import_path)
    expect(flash[:alert]).to eq(I18n.t("route_imports.errors.expired"))
  end

  it "prints every distinct correction error in the preview summary" do
    post route_imports_path, params: { file: upload }
    follow_redirect!
    token = preview_token

    post confirm_route_imports_path, params: {
      blob: token,
      courses: { "0" => { include: "1", name: "x" * 121, sport: "unknown" } }
    }

    expect(response).to have_http_status(:unprocessable_content)
    summary = response.parsed_body.at_css(".alert-danger")
    expect(summary.css("li").map { it.text.strip }).to eq([
      "Le nom d’un itinéraire ne peut pas dépasser 120 caractères.",
      "Choisissez un sport dans la liste."
    ])
    expect(summary.css("a").map { it["href"] }).to eq([ "#route-import-confirm", "#route-import-confirm" ])
  end

  it "requires at least one selected row and purges a cancelled preview" do
    post route_imports_path, params: { file: upload }
    follow_redirect!
    token = preview_token

    post confirm_route_imports_path, params: { blob: token, courses: { "0" => { include: "0" } } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.at_css(".alert-danger li").text.strip).to eq("Sélectionnez au moins un itinéraire à importer.")
    expect(user.segments).to be_empty

    delete cancel_route_imports_path(blob: token)
    expect(response).to redirect_to(new_route_import_path)
    expect(flash[:notice]).to eq(I18n.t("route_imports.cancel.success"))
  end
end
