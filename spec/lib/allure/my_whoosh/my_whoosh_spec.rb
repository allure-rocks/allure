# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Allure::MyWhoosh" do
  let(:login_url) { "https://services.mywhoosh.com/http-service/api/login" }
  let(:api_base) { "https://service14.mywhoosh.com" }
  let(:activities_url) { "#{api_base}#{Allure::MyWhoosh::Client::ACTIVITIES_PATH}" }
  let(:download_url) { "#{api_base}#{Allure::MyWhoosh::Client::DOWNLOAD_PATH}" }
  let(:http) { Allure::MyWhoosh::Http.new(min_interval: 0) }

  def login_body(overrides = {})
    JSON.generate({
      "Success" => true, "Message" => "Logged in",
      "AccessToken" => "A1", "RefreshToken" => "R1", "WhooshId" => "whoosh-1"
    }.merge(overrides))
  end

  def activity_row(id:, **overrides)
    {
      "id" => id, "title" => "AlUla endurance", "date" => 1_768_000_000.0,
      "startDatetime" => "2026-01-10T09:00:00.000Z", "activityFileId" => "file-#{id}",
      "distance" => 32.4, "rideDuration" => "01:31:54.000",
      "sportType" => "cycling", "routeName" => "AlUla"
    }.merge(overrides.transform_keys(&:to_s))
  end

  def page_body(rows:, total_pages: 1)
    JSON.generate({ "data" => { "results" => rows, "totalPages" => total_pages } })
  end

  def fit_bytes
    "\x0E\x10\x00\x00\x00\x00\x00\x00.FIT\x00\x00".b
  end

  def gpx_bytes
    "\xEF\xBB\xBF".b + Rails.root.join("spec/fixtures/gpx/with_extensions.gpx").binread
  end

  describe Allure::MyWhoosh::Auth do
    it "signs in with the payload the web client sends" do
      stub = stub_request(:post, login_url)
        .with(body: hash_including("Username" => "rider@example.test", "Password" => "secret",
                                   "Platform" => "Android", "Action" => 1001, "Authorization" => ""))
        .to_return(body: login_body)

      tokens = described_class.new(http:).sign_in(email: "rider@example.test", password: "secret")

      expect(stub).to have_been_requested
      expect(tokens).to have_attributes(access_token: "A1", refresh_token: "R1", whoosh_id: "whoosh-1")
      expect(tokens.expires_at).to be_nil
    end

    it "sends and keeps the device id a caller supplies" do
      stub = stub_request(:post, login_url)
        .with(body: hash_including("DeviceId" => "device-1"))
        .to_return(body: login_body("DeviceId" => "device-1"))

      tokens = described_class.new(http:).sign_in(email: "a@b.test", password: "x", device_id: "device-1")

      expect(stub).to have_been_requested
      expect(tokens.device_id).to eq("device-1")
    end

    it "keeps an expiry the answer declares" do
      stub_request(:post, login_url).to_return(body: login_body("ExpiresIn" => 3_600))

      tokens = described_class.new(http:).sign_in(email: "a@b.test", password: "x")

      expect(tokens.expires_at).to be_within(5).of(Time.now + 3_600)
    end

    it "reads the access token's own expiry when the answer declares none" do
      claims = Base64.urlsafe_encode64(JSON.generate("exp" => 1_768_000_000), padding: false)
      stub_request(:post, login_url).to_return(body: login_body("AccessToken" => "header.#{claims}.signature"))

      tokens = described_class.new(http:).sign_in(email: "a@b.test", password: "x")

      expect(tokens.expires_at).to eq(Time.at(1_768_000_000))
    end

    it "reports a refused sign-in without carrying the password, and keeps the answer for the probe" do
      stub_request(:post, login_url).to_return(body: login_body("Success" => false, "Message" => "Wrong password",
                                                                "DeviceTrustRequired" => true))

      expect { described_class.new(http:).sign_in(email: "a@b.test", password: "secret") }
        .to raise_error(Allure::MyWhoosh::Error::InvalidCredentials) { |error|
          expect(error.message).not_to include("secret")
          expect(error.payload).to include("Message" => "Wrong password", "DeviceTrustRequired" => true)
        }
    end

    it "reports a device that still needs its e-mail approval" do
      stub_request(:post, login_url).to_return(body: login_body(
        "Success" => false, "LoginType" => 6, "Message" => "Device trust verification required.",
        "DeviceId" => "device-1", "WhooshId" => "whoosh-1"
      ))

      expect { described_class.new(http:).sign_in(email: "a@b.test", password: "x", device_id: "device-1") }
        .to raise_error(Allure::MyWhoosh::Error::DeviceApproval) { |error|
          expect(error.payload).to include("LoginType" => 6, "DeviceId" => "device-1")
        }
    end

    it "treats a 401 as refused credentials" do
      stub_request(:post, login_url).to_return(status: 401)

      expect { described_class.new(http:).sign_in(email: "a@b.test", password: "x") }
        .to raise_error(Allure::MyWhoosh::Error::InvalidCredentials)
    end

    it "carries the server's Retry-After" do
      stub_request(:post, login_url).to_return(status: 429, headers: { "Retry-After" => "45" })

      expect { described_class.new(http:).sign_in(email: "a@b.test", password: "x") }
        .to raise_error(Allure::MyWhoosh::Error::RateLimited) { |error| expect(error.retry_after).to eq(45) }
    end

    it "refuses an answer without an access token" do
      stub_request(:post, login_url).to_return(body: "<html>")

      expect { described_class.new(http:).sign_in(email: "a@b.test", password: "x") }
        .to raise_error(Allure::MyWhoosh::Error::Unavailable)
    end

    it "refuses a successful answer that carries no token" do
      stub_request(:post, login_url).to_return(body: login_body("AccessToken" => ""))

      expect { described_class.new(http:).sign_in(email: "a@b.test", password: "x") }
        .to raise_error(Allure::MyWhoosh::Error::Unavailable)
    end
  end

  describe Allure::MyWhoosh::Client do
    subject(:client) { described_class.new(access_token: "A1", whoosh_id: "whoosh-1", http:) }

    it "reads a page and maps each row" do
      stub = stub_request(:post, activities_url)
        .with(body: { "sortDate" => "DESC", "page" => 1 },
              headers: { "Authorization" => "Bearer A1" })
        .to_return(body: page_body(rows: [ activity_row(id: "one") ], total_pages: 2))

      page = client.activities(page: 1)

      expect(stub).to have_been_requested
      expect(page.total_pages).to eq(2)
      expect(page.activities.first).to have_attributes(
        id: "one", activity_file_id: "file-one", title: "AlUla endurance",
        sport_type: "cycling", route_name: "AlUla",
        distance_m: be_within(0.5).of(32_400), duration_s: be_within(0.001).of(5_514)
      )
      expect(page.activities.first.started_at).to eq(Time.utc(2026, 1, 10, 9))
    end

    it "reads the epoch date when the listing has no wall clock" do
      stub_request(:post, activities_url)
        .to_return(body: page_body(rows: [ activity_row(id: "one", startDatetime: nil, date: 1_768_000_000) ]))

      expect(client.activities(page: 1).activities.first.started_at).to eq(Time.at(1_768_000_000).utc)
    end

    it "reads a millisecond timestamp and the `_id` another build writes" do
      row = activity_row(id: "one").except("id", "date", "startDatetime")
        .merge("_id" => "ride", "timestamp" => 1_768_000_000_000)
      stub_request(:post, activities_url).to_return(body: page_body(rows: [ row ]))

      activity = client.activities(page: 1).activities.first

      expect(activity.id).to eq("ride")
      expect(activity.started_at).to eq(Time.at(1_768_000_000).utc)
    end

    it "walks pages until the listing's last page" do
      stub_request(:post, activities_url)
        .with(body: { "sortDate" => "DESC", "page" => 1 })
        .to_return(body: page_body(rows: [ activity_row(id: "one") ], total_pages: 2))
      stub_request(:post, activities_url)
        .with(body: { "sortDate" => "DESC", "page" => 2 })
        .to_return(body: page_body(rows: [ activity_row(id: "two") ], total_pages: 2))

      rows = client.list(from: Date.new(2025, 12, 1), to: Date.new(2026, 1, 31))

      expect(rows.map(&:id)).to eq(%w[one two])
    end

    it "stops once a page reaches past the requested start" do
      old = activity_row(id: "old", startDatetime: "2025-01-05T09:00:00.000Z")
      stub_request(:post, activities_url)
        .with(body: { "sortDate" => "DESC", "page" => 1 })
        .to_return(body: page_body(rows: [ activity_row(id: "new"), old ], total_pages: 9))
      other = stub_request(:post, activities_url).with(body: { "sortDate" => "DESC", "page" => 2 })

      rows = client.list(from: Date.new(2026, 1, 1), to: Date.new(2026, 1, 31))

      expect(rows.map(&:id)).to eq(%w[new])
      expect(other).not_to have_been_requested
    end

    it "reports a refused token as an expired session" do
      stub_request(:post, activities_url).to_return(status: 401)

      expect { client.activities(page: 1) }.to raise_error(Allure::MyWhoosh::Error::SessionExpired)
    end

    it "verifies the token with one listing call" do
      stub = stub_request(:post, activities_url).to_return(body: page_body(rows: []))

      expect(client.verify!).to be(true)
      expect(stub).to have_been_requested.once
    end

    it "downloads the original file through the pre-signed URL" do
      signed = "https://mywhoosh-activities.s3.eu-west-1.amazonaws.com/activity.fit?X-Amz-Signature=abc"
      pointer = stub_request(:post, download_url)
        .with(body: { "fileId" => "file-one" })
        .to_return(body: JSON.generate("data" => signed))
      object = stub_request(:get, signed).to_return(body: fit_bytes)

      io = StringIO.new(+"", "w+b")
      client.download_activity_file("file-one", io:)

      expect(pointer).to have_been_requested
      expect(object).to have_been_requested
      expect(io.read).to eq(fit_bytes)
    end

    it "accepts a GPX original with a UTF-8 BOM" do
      signed = "https://mywhoosh-activities.s3.amazonaws.com/activity.gpx"
      stub_request(:post, download_url).to_return(body: JSON.generate("data" => signed))
      stub_request(:get, signed).to_return(body: gpx_bytes)
      io = StringIO.new(+"", "w+b")

      expect(client.download_activity_file("file-one", io:)).to equal(io)
      expect(Allure::ImportFormat.detect(io)).to eq(Allure::ImportFormat::GPX)
      expect(io.read).to eq(gpx_bytes)
    end

    it "downloads a recognized format other than FIT or GPX without judging it" do
      signed = "https://mywhoosh-activities.s3.amazonaws.com/activity.tcx"
      stub_request(:post, download_url).to_return(body: JSON.generate("data" => signed))
      stub_request(:get, signed).to_return(body: "<TrainingCenterDatabase></TrainingCenterDatabase>")
      io = StringIO.new(+"", "w+b")

      expect(client.download_activity_file("file-one", io:)).to equal(io)
      expect(io.read).to eq("<TrainingCenterDatabase></TrainingCenterDatabase>")
    end

    it "refuses a file pointer that is not HTTPS" do
      stub_request(:post, download_url)
        .to_return(body: JSON.generate("data" => "http://files.example.test/activity.fit"))

      expect { client.download_activity_file("file-one", io: StringIO.new) }
        .to raise_error(Allure::MyWhoosh::Error::NotFound)
    end

    it "refuses a file pointer outside the object store" do
      [
        "https://127.0.0.1/activity.fit",
        "https://169.254.169.254/latest/meta-data/",
        "https://files.example.test/activity.fit",
        "https://mywhoosh.s3.amazonaws.com.attacker.test/activity.fit",
        "https://user@mywhoosh.s3.amazonaws.com/activity.fit",
        "https://[bad/activity.fit"
      ].each do |pointer|
        stub_request(:post, download_url).to_return(body: JSON.generate("data" => pointer))

        expect { client.download_activity_file("file-one", io: StringIO.new) }
          .to raise_error(Allure::MyWhoosh::Error::NotFound), pointer
      end
    end

    it "reads the object store in either addressing style" do
      [
        "https://s3.eu-west-1.amazonaws.com/mywhoosh-activities/activity.fit",
        "https://mywhoosh-activities.s3.amazonaws.com/activity.fit"
      ].each do |signed|
        stub_request(:post, download_url).to_return(body: JSON.generate("data" => signed))
        stub_request(:get, signed).to_return(body: fit_bytes)
        io = StringIO.new(+"", "w+b")

        client.download_activity_file("file-one", io:)

        expect(io.string).to eq(fit_bytes)
      end
    end

    it "downloads an unrecognised content without judging it" do
      signed = "https://mywhoosh-activities.s3.amazonaws.com/activity.fit"
      stub_request(:post, download_url).to_return(body: JSON.generate("data" => signed))
      stub_request(:get, signed).to_return(body: "<html>nope</html>")
      io = StringIO.new(+"", "w+b")

      expect(client.download_activity_file("file-one", io:)).to equal(io)
      expect(io.read).to eq("<html>nope</html>")
    end

    it "reports a download answer with no URL" do
      stub_request(:post, download_url).to_return(body: JSON.generate("data" => ""))

      expect { client.download_activity_file("file-one", io: StringIO.new) }
        .to raise_error(Allure::MyWhoosh::Error::Unavailable)
    end
  end
end
