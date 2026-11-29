# frozen_string_literal: true

require "rails_helper"

RSpec.describe ImportConnections::Providers::MyWhoosh do
  subject(:provider) { described_class.new(connection) }

  let(:api_base) { "https://service14.mywhoosh.com" }
  let(:activities_url) { "#{api_base}#{Allure::MyWhoosh::Client::ACTIVITIES_PATH}" }
  let(:download_url) { "#{api_base}#{Allure::MyWhoosh::Client::DOWNLOAD_PATH}" }
  let(:connection) do
    create(:import_connection, :linked, provider: "my_whoosh", external_account_id: "whoosh-1",
                                        external_account_name: "rider@example.test",
                                        token_expires_at: 15.days.from_now,
                                        credentials: { "access_token" => "A1", "device_id" => "device-1",
                                                       "whoosh_id" => "whoosh-1" })
  end
  let(:fit) { "\x0E\x10\x00\x00\x00\x00\x00\x00.FIT".b + ("\x00".b * 20) }
  let(:signed_url) { "https://mywhoosh-activities.s3.eu-west-1.amazonaws.com/activity.fit?X-Amz-Signature=abc" }
  let(:row) do
    {
      "id" => "6b04a062ce0ddf62c2e2b834", "title" => "MyWhoosh - Amazonia",
      "startDatetime" => "2026-11-23T20:01:38.000Z", "date" => 1_763_928_098.0,
      "activityFileId" => "file-1", "distance" => 9.19, "rideDuration" => "00:19:56.000",
      "sportType" => "cycling", "routeName" => "Amazonia"
    }
  end
  let(:listed_activity) do
    remote_activity("6b04a062ce0ddf62c2e2b834", name: "MyWhoosh - Amazonia",
                    started_at: Time.utc(2026, 11, 23, 20, 1, 38),
                    ended_at: Time.utc(2026, 11, 23, 20, 21, 34),
                    sport_hint: "cycling_virtual",
                    provider_metadata: { "file_id" => "file-1" })
  end

  before do
    stub_const("Allure::MyWhoosh::Http::MIN_INTERVAL", 0)
    stub_request(:post, activities_url)
      .with(body: { "sortDate" => "DESC", "page" => 1 })
      .to_return(body: JSON.generate("data" => { "results" => [ row ], "totalPages" => 1 }))
    stub_request(:post, download_url)
      .with(body: { "fileId" => "file-1" })
      .to_return(body: JSON.generate("data" => signed_url))
    stub_request(:get, signed_url).to_return(body: fit)
  end

  it_behaves_like "an import provider"

  it "lists the window's activities with the virtual sport and the file id" do
    activities = provider.list(from: Time.utc(2026, 11, 1), to: Time.utc(2026, 11, 30))

    expect(activities.sole).to have_attributes(
      external_id: "6b04a062ce0ddf62c2e2b834", name: "MyWhoosh - Amazonia",
      started_at: Time.utc(2026, 11, 23, 20, 1, 38),
      ended_at: Time.utc(2026, 11, 23, 20, 21, 34),
      sport_hint: "cycling_virtual", geometry: true, manual: false,
      provider_metadata: { "file_id" => "file-1" }
    )
  end

  it "round trips the file id through an entry's metadata" do
    activity = provider.list(from: Time.utc(2026, 11, 1), to: Time.utc(2026, 11, 30)).sole

    rebuilt = Allure::RemoteImports::RemoteActivity.from_metadata(activity.external_id, activity.metadata)

    expect(rebuilt.provider_metadata).to eq(activity.provider_metadata)
  end

  describe "an activity MyWhoosh has not finished writing" do
    include ActiveSupport::Testing::TimeHelpers

    def stub_listing(*rows)
      stub_request(:post, activities_url)
        .with(body: { "sortDate" => "DESC", "page" => 1 })
        .to_return(body: JSON.generate("data" => { "results" => rows, "totalPages" => 1 }))
    end

    def listed
      provider.list(from: Time.utc(2026, 11, 1), to: Time.utc(2026, 11, 30))
    end

    it "lists an activity once its declared end has settled" do
      travel_to Time.utc(2026, 11, 23, 21, 0) do
        expect(listed.sole.ended_at).to eq(Time.utc(2026, 11, 23, 20, 21, 34))
      end
    end

    it "leaves out an activity that carries no activity file yet" do
      stub_listing(row.except("activityFileId"))
      travel_to Time.utc(2026, 11, 23, 21, 0) do
        expect(listed).to be_empty
      end
    end

    it "leaves out the activity the athlete is still riding" do
      travel_to Time.utc(2026, 11, 23, 20, 10) do
        expect(listed).to be_empty
      end
    end

    it "leaves out an activity whose declared end is still in the future" do
      stub_listing(row.merge("rideDuration" => "01:30:00.000"))
      travel_to Time.utc(2026, 11, 23, 21, 0) do
        expect(listed).to be_empty
      end
    end
  end

  it "fetches the FIT with the declared virtual sport and the listed title" do
    fetched = provider.fetch(listed_activity)

    expect(fetched).to have_attributes(filename: "my-whoosh-6b04a062ce0ddf62c2e2b834.fit",
                                       declared_sport: "cycling_virtual",
                                       title: "MyWhoosh - Amazonia")
    expect(fetched.io.read.bytesize).to eq(fit.bytesize)
  ensure
    fetched&.io&.close
  end

  it "skips an activity without a file id in its metadata" do
    activity = remote_activity("1", provider_metadata: {})

    expect { provider.fetch(activity) }.to raise_error(Allure::RemoteImports::Error::NotFound)
  end

  it "verifies the token with one listing call" do
    expect(provider.verify!).to be(true)
  end

  it "turns a refused token into an authentication error" do
    stub_request(:post, activities_url).to_return(status: 401)

    expect { provider.verify! }.to raise_error(Allure::RemoteImports::Error::AuthError)
  end

  it "turns a rate limit into a pause" do
    stub_request(:post, activities_url).to_return(status: 429, headers: { "Retry-After" => "30" })

    expect { provider.verify! }.to raise_error(Allure::RemoteImports::Error::RateLimited) { |error|
      expect(error.retry_at).to be_within(1.minute).of(15.minutes.from_now)
    }
  end

  it "has no equipment and no photos" do
    expect(provider.equipment).to eq([])
    expect(provider.photos(listed_activity)).to eq(Allure::RemoteImports::PhotoSet.new)
  end
end
