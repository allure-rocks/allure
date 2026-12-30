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
  let(:gpx) { "\xEF\xBB\xBF".b + Rails.root.join("spec/fixtures/gpx/with_extensions.gpx").binread }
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

  def stub_listing(*rows)
    stub_request(:post, activities_url)
      .with(body: { "sortDate" => "DESC", "page" => 1 })
      .to_return(body: JSON.generate("data" => { "results" => rows, "totalPages" => 1 }))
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

  it "fetches the FIT with the declared virtual sport, the platform name and the listed title" do
    fetched = provider.fetch(listed_activity)

    expect(fetched).to have_attributes(filename: "my-whoosh-6b04a062ce0ddf62c2e2b834.fit",
                                       declared_sport: "cycling_virtual",
                                       device_name: "MyWhoosh",
                                       title: "MyWhoosh - Amazonia")
    expect(fetched.io.read.bytesize).to eq(fit.bytesize)
  ensure
    fetched&.io&.close
  end

  it "fetches a GPX with a BOM and uses its detected extension" do
    stub_request(:get, signed_url).to_return(body: gpx)

    fetched = provider.fetch(listed_activity)

    expect(fetched.filename).to eq("my-whoosh-6b04a062ce0ddf62c2e2b834.gpx")
    expect(fetched.device_name).to eq("MyWhoosh")
    expect(Allure::ImportFormat.detect(fetched.io)).to eq(Allure::ImportFormat::GPX)
    track = Allure::Gpx::Parser.new.parse(fetched.io)
    expect(track.points_count).to eq(3)
    expect(track.segments.first.points.map(&:heart_rate)).to eq([ 140, 150, 160 ])
  ensure
    fetched&.io&.close
  end

  it "fetches a FIT whose listed sport is not mapped, with no declared sport" do
    activity = remote_activity("6b04a062ce0ddf62c2e2b834", name: "MyWhoosh - Amazonia",
                                                   started_at: Time.utc(2026, 11, 23, 20, 1, 38),
                                                   ended_at: Time.utc(2026, 11, 23, 20, 21, 34),
                                                   sport_hint: nil,
                                                   provider_metadata: { "file_id" => "file-1" })

    fetched = provider.fetch(activity)

    expect(fetched).to have_attributes(
      filename: "my-whoosh-6b04a062ce0ddf62c2e2b834.fit",
      declared_sport: nil,
      device_name: "MyWhoosh"
    )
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

  describe "end-to-end batch import" do
    include ActiveJob::TestHelper

    around { |example| with_remote_import_enabled("my_whoosh") { example.run } }

    let(:user) { connection.user }

    before do
      allow(Workouts::RenderRouteImageJob).to receive(:perform_later)
      allow(Segments::MatchWorkoutJob).to receive(:perform_later)
    end

    # Builds a synthetic GPX original: never a real route. The creator is
    # what the file names itself; type is the optional <type> signal; each
    # point carries a power reading.
    def synthetic_gpx(creator:, type: nil, started_at: Time.utc(2026, 11, 23, 20, 1, 38), bom: false)
      type_xml = type ? "    <type>#{type}</type>\n" : ""
      points_xml = (0..2).map do |i|
        time = (started_at + i * 60).utc.iso8601
        <<~XML
          <trkpt lat="45.000#{i}" lon="6.400#{i}">
            <time>#{time}</time>
            <extensions>
              <gpxtpx:TrackPointExtension>
                <gpxtpx:power>#{200 + i * 10}</gpxtpx:power>
              </gpxtpx:TrackPointExtension>
            </extensions>
          </trkpt>
        XML
      end.join
      xml = <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="#{creator}"
             xmlns="http://www.topografix.com/GPX/1/1"
             xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
          <trk>
        #{type_xml}    <trkseg>
        #{points_xml}    </trkseg>
          </trk>
        </gpx>
      XML
      (bom ? "\xEF\xBB\xBF".b : +"".b) + xml
    end

    def listing_row(id:, file_id:, sport_type:, started_at: Time.utc(2026, 11, 23, 20, 1, 38))
      {
        "id" => id, "title" => "MyWhoosh ride #{id}",
        "startDatetime" => started_at.utc.iso8601, "date" => started_at.to_f,
        "activityFileId" => file_id, "distance" => 9.19, "rideDuration" => "00:19:56.000",
        "sportType" => sport_type, "routeName" => "Amazonia"
      }
    end

    def stub_download(file_id, signed_url, body)
      stub_request(:post, download_url)
        .with(body: { "fileId" => file_id })
        .to_return(body: JSON.generate("data" => signed_url))
      stub_request(:get, signed_url).to_return(body:)
    end

    def run_batch
      batch = create(:workout_import_batch, user:, source: "my_whoosh", import_connection: connection,
                                            sport: nil, range_from: Date.new(2026, 11, 1),
                                            range_to: Date.new(2026, 11, 30))
      Workouts::RemoteImportBatchJob.perform_now(batch)
      batch
    end

    it "imports a GPX whose creator is a generic suffix as a MyWhoosh virtual ride" do
      catalog_sport("cycling_virtual")
      gpx = synthetic_gpx(creator: "with barometer", type: "cycling", bom: true)
      stub_listing(listing_row(id: "ride-1", file_id: "file-1", sport_type: "cycling"))
      stub_download("file-1", "https://mywhoosh-activities.s3.amazonaws.com/a.gpx", gpx)

      batch = nil
      expect { batch = run_batch }.to change(Workout, :count).by(1)

      workout = Workout.sole
      expect(workout).to have_attributes(
        source: "MyWhoosh", import_format: "gpx", average_power: be_present
      )
      expect(workout.sport.slug).to eq("cycling_virtual")
      expect(workout.practice_place).to eq("my_whoosh")
      expect(batch.entries.sole).to have_attributes(status: "imported")
    end

    it "lets the importer refuse one unreadable file without blocking its neighbours" do
      catalog_sport("cycling_virtual")
      stub_listing(
        listing_row(id: "ride-1", file_id: "file-1", sport_type: "cycling", started_at: Time.utc(2026, 11, 23, 20, 1, 38)),
        listing_row(id: "ride-2", file_id: "file-2", sport_type: "cycling", started_at: Time.utc(2026, 11, 22, 20, 1, 38)),
        listing_row(id: "ride-3", file_id: "file-3", sport_type: "cycling", started_at: Time.utc(2026, 11, 21, 20, 1, 38))
      )
      stub_download("file-1", "https://mywhoosh-activities.s3.amazonaws.com/a.gpx",
                    synthetic_gpx(creator: "with barometer", type: "cycling", started_at: Time.utc(2026, 11, 23, 20, 1, 38)))
      refused = stub_request(:get, "https://mywhoosh-activities.s3.amazonaws.com/b.bin")
        .to_return(body: "<html>not an activity file</html>")
      stub_request(:post, download_url)
        .with(body: { "fileId" => "file-2" })
        .to_return(body: JSON.generate("data" => "https://mywhoosh-activities.s3.amazonaws.com/b.bin"))
      stub_download("file-3", "https://mywhoosh-activities.s3.amazonaws.com/c.gpx",
                    synthetic_gpx(creator: "with barometer", type: "cycling", started_at: Time.utc(2026, 11, 21, 20, 1, 38)))

      batch = nil
      expect { batch = run_batch }.to change(Workout, :count).by(2)

      entries = batch.entries.order(:position).to_a
      expect(entries[0]).to have_attributes(status: "imported")
      expect(entries[1]).to have_attributes(
        status: "failed",
        error_message: I18n.t("workouts.import.errors.unsupported_format")
      )
      expect(entries[2]).to have_attributes(status: "imported")
      expect(refused).to have_been_requested.once
    end

    it "skips an unmapped sportType whose GPX names a real-world sport" do
      catalog_sport("cycling_virtual")
      catalog_sport("cycling")
      gpx = synthetic_gpx(creator: "with barometer", type: "cycling")
      stub_listing(listing_row(id: "ride-1", file_id: "file-1", sport_type: "triathlon"))
      stub_download("file-1", "https://mywhoosh-activities.s3.amazonaws.com/a.gpx", gpx)

      batch = nil
      expect { batch = run_batch }.not_to change(Workout, :count)

      expect(batch.entries.sole).to have_attributes(status: "skipped", skip_reason: "unsupported_sport")
    end
  end
end
