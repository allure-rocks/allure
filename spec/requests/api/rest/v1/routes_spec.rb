# frozen_string_literal: true

require "rails_helper"

RSpec.describe "REST API routes (docs/dev/API.md)", type: :request do
  let(:user) { create(:user) }
  let(:sport) { catalog_sport("cycling") }
  let(:headers) { api_headers_for(user, scopes: %w[read write]) }

  before { sport }

  def gpx(second_longitude: 6.4092, name: "Planned col", extra_point: "", extra_segment: "", extra_track: "")
    <<~GPX
      <?xml version="1.0" encoding="UTF-8"?>
      <gpx version="1.1" creator="spec" xmlns="http://www.topografix.com/GPX/1/1">
        <trk>
          <name>#{name}</name>
          <desc>A planned reference line</desc>
          <trkseg>
            <trkpt lat="45.0710" lon="6.4074"><ele>100</ele></trkpt>
            <trkpt lat="45.0728" lon="#{second_longitude}"><ele>112</ele></trkpt>
            #{extra_point}
          </trkseg>
          #{extra_segment}
        </trk>
        #{extra_track}
      </gpx>
    GPX
  end

  def upload(content = gpx, filename: "planned.gpx")
    Rack::Test::UploadedFile.new(StringIO.new(content), "application/gpx+xml", original_filename: filename)
  end

  def create_route(content = gpx, **params)
    post "/api/rest/v1/routes", params: { file: upload(content), **params }, headers: headers
  end

  it "imports one timestamp-less GPX as a private route without a source workout" do
    create_route(name: "My planned col", sport: "cycling", import_key: "wanderer-42")

    expect(response).to have_http_status(:created)
    expect_api_contract
    route = user.segments.sole
    expect(route).to have_attributes(kind: "route", visibility: "private", source_workout: nil,
                                     name: "My planned col", sport: sport, import_key: "wanderer-42")
    expect(response.parsed_body).to include("id" => route.to_param, "name" => "My planned col", "sport" => "cycling",
                                            "imported" => true, "import_key" => "wanderer-42")
    expect(response.headers["Location"]).to end_with("/api/rest/v1/routes/#{route.to_param}")
  end

  it "returns the existing route for an identical import and refuses a changed geometry under the same key" do
    create_route(import_key: "wanderer-42")
    first_id = response.parsed_body["id"]

    create_route(import_key: "wanderer-42")
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["id"]).to eq(first_id)
    expect(user.segments.count).to eq(1)

    create_route(gpx(second_longitude: 6.4100), import_key: "wanderer-42")
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["errors"]).to include(include("field" => "import_key", "code" => "geometry_changed"))
    expect(user.segments.count).to eq(1)
  end

  it "joins touching segments and replays the same unsplit line under another key" do
    third = '<trkpt lat="45.0740" lon="6.4100"><ele>120</ele></trkpt>'
    split = gpx(extra_segment: "<trkseg><trkpt lat=\"45.0728\" lon=\"6.4092\"><ele>112</ele></trkpt>#{third}</trkseg>")

    create_route(split, import_key: "wanderer-split")

    expect(response).to have_http_status(:created)
    expect_api_contract
    first_id = response.parsed_body["id"]

    create_route(gpx(extra_point: third), import_key: "wanderer-unsplit")

    expect(response).to have_http_status(:ok)
    expect_api_contract
    expect(response.parsed_body["id"]).to eq(first_id)
    expect(user.segments.count).to eq(1)
  end

  it "accepts query name and import_key with only a multipart file and preserves import replay rules" do
    query = { name: "Lunch Loop", import_key: "wanderer:abc123def456ghi" }.to_query
    path = "/api/rest/v1/routes?#{query}"

    post path, params: { file: upload }, headers: headers

    expect(response).to have_http_status(:created)
    expect_api_contract
    route = user.segments.sole
    expect(route).to have_attributes(name: "Lunch Loop", import_key: "wanderer:abc123def456ghi")
    first_id = response.parsed_body["id"]
    expect(first_id).to eq(route.to_param)

    post path, params: { file: upload }, headers: headers

    expect(response).to have_http_status(:ok)
    expect_api_contract
    expect(response.parsed_body["id"]).to eq(first_id)
    expect(user.segments.count).to eq(1)

    post path, params: { file: upload(gpx(second_longitude: 6.4100)) }, headers: headers

    expect(response).to have_http_status(:unprocessable_content)
    expect_api_contract
    expect(response.parsed_body["errors"]).to include(include("field" => "import_key", "code" => "geometry_changed"))
    expect(user.segments.count).to eq(1)
  end

  it "keeps query values when name and import_key are also multipart fields" do
    query = { name: "Query name", import_key: "wanderer:query" }.to_query

    post "/api/rest/v1/routes?#{query}",
         params: { file: upload, name: "Form name", import_key: "wanderer:form" }, headers: headers

    expect(response).to have_http_status(:created)
    expect_api_contract
    expect(user.segments.sole).to have_attributes(name: "Query name", import_key: "wanderer:query")
  end

  it "rejects an import_key over 255 characters in the query" do
    query = { import_key: "x" * 256 }.to_query

    post "/api/rest/v1/routes?#{query}", params: { file: upload }, headers: headers

    expect(response).to have_http_status(:unprocessable_content)
    expect_api_contract(request: false)
    expect(response.parsed_body["errors"]).to include(include("field" => "import_key", "code" => "too_long"))
    expect(user.segments.count).to eq(0)
  end

  it "replays an Idempotency-Key response without importing twice" do
    keyed = headers.merge("Idempotency-Key" => "route-upload-1")
    post "/api/rest/v1/routes", params: { file: upload, import_key: "wanderer-42" }, headers: keyed
    first = response.parsed_body

    post "/api/rest/v1/routes", params: { file: upload, import_key: "wanderer-42" }, headers: keyed

    expect(response).to have_http_status(:created)
    expect(response.headers["Idempotency-Replayed"]).to eq("true")
    expect(response.parsed_body).to eq(first)
    expect(user.segments.count).to eq(1)
  end

  it "lists only the token owner's routes, with import keys, cursor pagination and updated_since" do
    older = create(:segment, :route, user:, sport:, name: "Older", updated_at: 2.days.ago)
    newer = create(:segment, :route, user:, sport:, name: "Newer", updated_at: 1.hour.ago,
                   import_key: "wanderer-newer", import_digest: Digest::SHA256.hexdigest("newer"))
    create(:segment, user:, sport:, name: "Not a route")
    create(:segment, :route, sport:, name: "Someone else's")

    get "/api/rest/v1/routes", params: { limit: 1 }, headers: headers
    expect(response).to have_http_status(:ok)
    expect_api_contract
    expect(response.parsed_body["data"].pluck("id")).to eq([ newer.to_param ])
    expect(response.parsed_body["data"].first).to include("imported" => true, "import_key" => "wanderer-newer")
    cursor = response.parsed_body["next_cursor"]
    expect(cursor).to be_present

    get "/api/rest/v1/routes", params: { limit: 1, cursor: }, headers: headers
    expect_api_contract
    expect(response.parsed_body["data"].pluck("id")).to eq([ older.to_param ])
    expect(response.parsed_body["data"].first).to include("imported" => false, "import_key" => nil)

    get "/api/rest/v1/routes", params: { updated_since: 1.day.ago.iso8601 }, headers: headers
    expect(response.parsed_body["data"].pluck("id")).to eq([ newer.to_param ])
  end

  it "shows a route and answers 404 for another account's route or a different course kind" do
    route = create(:segment, :route, user:, sport:)
    other = create(:segment, :route, sport:)
    segment = create(:segment, user:, sport:)

    get "/api/rest/v1/routes/#{route.to_param}", headers: headers
    expect(response).to have_http_status(:ok)
    expect_api_contract
    expect(response.parsed_body).to include("id" => route.to_param, "description" => route.description)

    get "/api/rest/v1/routes/#{other.to_param}", headers: headers
    expect(response).to have_http_status(:not_found)
    get "/api/rest/v1/routes/#{segment.to_param}", headers: headers
    expect(response).to have_http_status(:not_found)
  end

  it "serves the complete owner GPX without timestamps and supports ETag revalidation" do
    create_route
    route = user.segments.sole

    get "/api/rest/v1/routes/#{route.to_param}/gpx", headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("application/gpx+xml")
    expect_api_contract
    document = Nokogiri::XML(response.body)
    expect(document.xpath("//gpx:time", "gpx" => "http://www.topografix.com/GPX/1/1")).to be_empty
    points = document.xpath("//gpx:trkpt", "gpx" => "http://www.topografix.com/GPX/1/1")
    expect(points.map { |point| [ point["lon"], point["lat"] ] }).to eq([ [ "6.4074000", "45.0710000" ],
                                                                           [ "6.4092000", "45.0728000" ] ])
    expect(points.first.at_xpath("gpx:ele", "gpx" => "http://www.topografix.com/GPX/1/1").text).to eq("100.00")

    get "/api/rest/v1/routes/#{route.to_param}/gpx", headers: headers.merge("If-None-Match" => response.headers["ETag"])
    expect(response).to have_http_status(:not_modified)
  end

  it "lets an import-only token create a route but not list routes" do
    import_only = api_headers_for(user, scopes: %w[import])

    post "/api/rest/v1/routes", params: { file: upload, import_key: "import-only" }, headers: import_only

    expect(response).to have_http_status(:created)
    expect_api_contract
    expect(user.segments.sole.import_key).to eq("import-only")

    get "/api/rest/v1/routes", headers: import_only

    expect(response).to have_http_status(:forbidden)
    expect_api_contract
    expect(response.parsed_body["code"]).to eq("insufficient_scope")
  end

  it "keeps write for creation and read for reads" do
    route = create(:segment, :route, user:, sport:)
    read_only = api_headers_for(user, scopes: %w[read])
    write_only = api_headers_for(user, scopes: %w[write])

    post "/api/rest/v1/routes", params: { file: upload, import_key: "write-only" }, headers: write_only
    expect(response).to have_http_status(:created)
    expect_api_contract

    post "/api/rest/v1/routes", params: { file: upload }, headers: read_only
    expect(response).to have_http_status(:forbidden)
    expect_api_contract
    expect(response.parsed_body["code"]).to eq("insufficient_scope")

    get "/api/rest/v1/routes/#{route.to_param}", headers: write_only
    expect(response).to have_http_status(:forbidden)
    expect_api_contract
    expect(response.parsed_body["code"]).to eq("insufficient_scope")
  end

  it "uses the position for a nameless track that has a gap" do
    gap = '<trkseg><trkpt lat="45.02" lon="6.02"/><trkpt lat="45.03" lon="6.03"/></trkseg>'

    create_route(gpx(name: "", extra_segment: gap))

    expect(response).to have_http_status(:unprocessable_content)
    expect_api_contract
    expect(response.parsed_body["errors"]).to include(
      include("field" => "file", "code" => "multiple_parts", "detail" => "Track 1 was refused (multiple_parts).")
    )
  end

  it "refuses a missing file, a non-GPX file, an unknown sport and a multi-track file" do
    post "/api/rest/v1/routes", params: {}, headers: headers
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["errors"]).to include(include("field" => "file", "code" => "required"))

    post "/api/rest/v1/routes", params: { file: upload(gpx, filename: "planned.txt") }, headers: headers
    expect(response.parsed_body["errors"]).to include(include("field" => "file", "code" => "not_gpx"))

    create_route(sport: "quidditch")
    expect(response.parsed_body["errors"]).to include(include("field" => "sport", "code" => "unknown_sport"))

    extra = "<trk><name>Second</name><trkseg><trkpt lat=\"45\" lon=\"6\"/><trkpt lat=\"45.01\" lon=\"6\"/></trkseg></trk>"
    create_route(gpx(extra_track: extra))
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["errors"]).to include(include("field" => "file", "code" => "one_route"))
    expect(user.segments.count).to eq(0)
  end

  it "rejects an invalid updated_since and a malformed id" do
    get "/api/rest/v1/routes", params: { updated_since: "yesterday" }, headers: headers
    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body["code"]).to eq("invalid_parameter")

    get "/api/rest/v1/routes/not-an-id", headers: headers
    expect(response).to have_http_status(:not_found)
  end
end
