# frozen_string_literal: true

require "rails_helper"

RSpec.describe ImportConnections::Linking do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }

  it "keeps only the MyWhoosh device id across a new attempt" do
    connection = ImportConnection.for(user, "my_whoosh")
    connection.update!(status: "expired",
                       credentials: { "access_token" => "A1", "device_id" => "device-1", "whoosh_id" => "whoosh-1" })

    described_class.new(connection).start!(email: "rider@example.test", password: "secret-pass")

    expect(connection.reload.credentials).to eq(
      "device_id" => "device-1", "pending_email" => "rider@example.test",
      "pending_password" => "secret-pass", "return_status" => "expired"
    )
  end

  it "drops the other secrets of a previous attempt" do
    connection = ImportConnection.for(user, "zwift")
    connection.update!(status: "expired", credentials: { "player_id" => "42" })

    described_class.new(connection).start!(email: "rider@example.test", password: "secret-pass")

    expect(connection.reload.credentials.keys).to contain_exactly("pending_email", "pending_password", "return_status")
  end
end
