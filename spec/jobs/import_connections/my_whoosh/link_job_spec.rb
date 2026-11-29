# frozen_string_literal: true

require "rails_helper"

RSpec.describe ImportConnections::MyWhoosh::LinkJob do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:connection) { ImportConnection.for(user, "my_whoosh") }
  let(:session) { instance_double(Allure::MyWhoosh::Auth) }
  let(:api_base) { "https://service14.mywhoosh.com" }
  let(:activities_url) { "#{api_base}#{Allure::MyWhoosh::Client::ACTIVITIES_PATH}" }
  let(:tokens) do
    Allure::MyWhoosh::Auth::Tokens.new(
      access_token: "A1", refresh_token: "R1", whoosh_id: "whoosh-1",
      device_id: "device-1", expires_at: 15.days.from_now
    )
  end

  around { |example| with_remote_import_enabled("my_whoosh") { example.run } }

  before do
    stub_const("Allure::MyWhoosh::Http::MIN_INTERVAL", 0)
    allow(described_class).to receive(:perform_later)
    ImportConnections::Linking.new(connection).start!(email: "rider@example.test", password: "secret-pass")
    stub_request(:post, activities_url)
      .with(body: { "sortDate" => "DESC", "page" => 1 })
      .to_return(body: JSON.generate("data" => { "results" => [], "totalPages" => 1 }))
  end

  def run = described_class.perform_now(connection.reload, session:)

  it "keeps the password out of the job arguments" do
    expect(described_class).to have_received(:perform_later).with(connection)
  end

  it "links and keeps only the access token, the device id and the player id" do
    allow(session).to receive(:sign_in)
      .with(email: "rider@example.test", password: "secret-pass", device_id: anything)
      .and_return(tokens)

    run

    expect(connection.reload).to have_attributes(
      status: "linked", external_account_id: "whoosh-1", external_account_name: "rider@example.test"
    )
    expect(connection.credentials).to eq("access_token" => "A1", "device_id" => "device-1",
                                         "whoosh_id" => "whoosh-1")
    expect(connection.token_expires_at).to be_within(1.minute).of(15.days.from_now)
  end

  it "reuses the device id a first attempt stored, so the approval still applies" do
    connection.update!(credentials: connection.credentials.to_h.merge("device_id" => "device-kept"))
    allow(session).to receive(:sign_in)
      .with(email: "rider@example.test", password: "secret-pass", device_id: "device-kept")
      .and_return(Allure::MyWhoosh::Auth::Tokens.new(access_token: "A1", whoosh_id: "whoosh-1",
                                                     device_id: nil, expires_at: 15.days.from_now))

    run

    expect(connection.reload.credentials["device_id"]).to eq("device-kept")
  end

  it "keeps the stored device id when the member submits the password again" do
    connection.update!(status: "unlinked", credentials: { "device_id" => "device-kept" })

    ImportConnections::Linking.new(connection).start!(email: "rider@example.test", password: "secret-pass")

    expect(connection.reload.credential(:device_id)).to eq("device-kept")
    expect(connection.credential(:pending_password)).to eq("secret-pass")
  end

  it "asks for the e-mail approval and keeps the device, without keeping the password" do
    allow(session).to receive(:sign_in)
      .and_raise(Allure::MyWhoosh::Error::DeviceApproval, "Device trust verification required.")

    run

    expect(connection.reload).to have_attributes(
      status: "unlinked", credentials: hash_including("device_id" => anything)
    )
    expect(connection.last_sync_error).to eq(
      I18n.t("settings.connections.my_whoosh.errors.device_approval", locale: user.locale)
    )
  end

  it "keeps the device id the approval answer names, and submits that one next time" do
    allow(session).to receive(:sign_in)
      .with(email: "rider@example.test", password: "secret-pass", device_id: anything)
      .and_raise(Allure::MyWhoosh::Error::DeviceApproval.new("Device trust verification required.",
                                                             payload: { "DeviceId" => "device-named" }))

    run

    expect(connection.reload.credential(:device_id)).to eq("device-named")

    ImportConnections::Linking.new(connection).start!(email: "rider@example.test", password: "secret-pass")
    allow(session).to receive(:sign_in)
      .with(email: "rider@example.test", password: "secret-pass", device_id: "device-named")
      .and_return(tokens)

    run

    expect(connection.reload.status).to eq("linked")
  end

  {
    Allure::MyWhoosh::Error::InvalidCredentials => "invalid_credentials",
    Allure::MyWhoosh::Error::RateLimited => "rate_limited",
    Allure::MyWhoosh::Error::Unavailable => "unavailable"
  }.each do |error, reason|
    it "returns to the previous state with the reason on #{reason}" do
      allow(session).to receive(:sign_in).and_raise(error, "no")

      run

      expect(connection.reload).to have_attributes(
        status: "unlinked",
        last_sync_error: I18n.t("settings.connections.my_whoosh.errors.#{reason}", locale: user.locale)
      )
      expect(connection.credentials).not_to have_key("pending_password")
    end
  end

  it "expires a link whose token does not open the listing" do
    allow(session).to receive(:sign_in).and_return(tokens)
    stub_request(:post, activities_url).to_return(status: 401)

    run

    expect(connection.reload.status).to eq("expired")
  end

  it "resumes the batches a dead token left queued" do
    allow(session).to receive(:sign_in).and_return(tokens)
    batch = create(:workout_import_batch, user:, source: "my_whoosh", import_connection: connection,
                                          status: "queued", trigger: "scheduled")

    expect { run }.to have_enqueued_job(Workouts::RemoteImportBatchJob).with(batch)
  end
end
