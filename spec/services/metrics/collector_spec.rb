# frozen_string_literal: true

require "rails_helper"

RSpec.describe Metrics::Collector do
  before { clear_solid_queue! }

  it "fills the declared gauges from a fresh snapshot" do
    user = create(:user)
    create(:workout, user:, sport: catalog_sport("running"))

    described_class.refresh!

    expect(metric_value(:info, version: Allure::VERSION)).to eq(1)
    expect(metric_value(:users, state: "active")).to eq(User.where(suspended_at: nil).count)
    expect(metric_value(:users, state: "suspended")).to eq(0)
    expect(metric_value(:workouts)).to eq(Workout.count)
    expect(metric_value(:workouts_new_7d)).to eq(Workout.where(created_at: 7.days.ago..).count)
    expect(metric_value(:users_active_workout_7d)).to eq(1)
    expect(metric_value(:jobs_database_up)).to eq(1)
    expect(metric_value(:jobs_ready, queue: "default")).to eq(0)
    expect(metric_value(:jobs_ready, queue: "webhooks")).to eq(0)
    expect(metric_value(:jobs_ready, queue: "other")).to eq(0)
    expect(metric_value(:federation_inbox_items, status: "pending")).to eq(0)
    expect(metric_value(:federation_peer_policies)).to eq(FederationPeerPolicy.count)
    expect(metric_value(:process_threads)).to be_positive
  end

  it "counts assistant summary rows by status" do
    create(:workout_summary, :ready, workout: create(:workout))
    create(:workout_summary, :failed, workout: create(:workout))

    described_class.refresh!

    expect(metric_value(:workout_summaries, status: "ready")).to eq(1)
    expect(metric_value(:workout_summaries, status: "failed")).to eq(1)
    expect(metric_value(:workout_summaries, status: "pending")).to eq(0)
  end

  it "counts push subscriptions, never naming a device" do
    with_push_env do
      user = create(:user)
      2.times { create_push_subscription(session: user.sessions.create!(auth_method: "password")) }

      described_class.refresh!
    end

    expect(metric_value(:push_subscriptions)).to eq(2)
  end

  it "labels storage record types like the administration console" do
    workout = create(:workout, user: create(:user), sport: catalog_sport("running"))
    workout.original_file.attach(io: StringIO.new("<gpx/>"), filename: "route.gpx",
                                 content_type: "application/gpx+xml")

    described_class.refresh!

    expect(metric_value(:storage_attachments, record_type: "workout")).to be >= 1
    expect(metric_value(:storage_attachments, record_type: "Workout")).to be_nil
    expect(metric_value(:storage_bytes_by_record, record_type: "workout", name: "original_file")).to be_positive
  end

  it "marks the queue database down and emits no queue series" do
    allow(SolidQueue::ReadyExecution).to receive(:group).and_raise(ActiveRecord::ConnectionNotEstablished)

    described_class.refresh!

    expect(metric_value(:jobs_database_up)).to eq(0)
    expect(metric_value(:jobs_ready, queue: "default")).to be_nil
  end

  it "zero-fills enum series so panels do not flap" do
    described_class.refresh!

    expect(metric_value(:workout_publications, status: "active", audience: "public")).to eq(0)
    expect(metric_value(:federation_deliveries, status: "failed")).to eq(0)
    expect(metric_value(:federation_remote_actors, capability_profile: "unknown")).to eq(0)
    expect(metric_value(:segments, kind: "route", visibility: "private")).to eq(0)
    expect(metric_value(:import_batches, status: "failed", source: "exr")).to eq(0)
    expect(metric_value(:import_connections, provider: "exr", status: "revoked")).to eq(0)
    expect(metric_value(:import_connection_errors, provider: "garmin_connect")).to eq(0)
  end

  it "reports remote import connections by provider and state, and the stalest sync" do
    with_remote_import_enabled do
      create(:import_connection, :linked, last_synced_at: 3.hours.ago, last_sync_error: "down")
      create(:import_connection, :linked, last_synced_at: 10.minutes.ago)
      create(:import_connection, provider: "exr", status: "expired")
      create(:workout_import_batch, user: create(:user), sport: nil, source: "garmin_connect",
                                    import_connection: ImportConnection.first)
      Metrics::Cache.reset!

      described_class.refresh!

      expect(metric_value(:import_connections, provider: "garmin_connect", status: "linked")).to eq(2)
      expect(metric_value(:import_connections, provider: "exr", status: "expired")).to eq(1)
      expect(metric_value(:import_connection_errors, provider: "garmin_connect")).to eq(1)
      expect(metric_value(:import_connection_sync_age_seconds, provider: "garmin_connect")).to be_within(60).of(3.hours)
      expect(metric_value(:import_connection_sync_age_seconds, provider: "exr")).to eq(0)
      expect(metric_value(:import_batches, status: "queued", source: "garmin_connect")).to eq(1)
    end
  end

  it "exports durable assistant counters with closed zero-filled labels" do
    MetricCounter.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 3)
    MetricCounter.add(name: "ai_requests_total", labels: { kind: "summary", result: "invalid" }, by: 2)
    MetricCounter.add(name: "ai_tokens_total", labels: { kind: "summary", direction: "prompt" }, by: 120)
    MetricCounter.add(name: "ai_request_duration_seconds_total", labels: { kind: "summary" }, by: 1.5)
    MetricCounter.add(name: "unknown_total", labels: { secret: "do-not-export" }, by: 99)
    MetricCounter.add(name: "ai_requests_total", labels: { kind: "summary", result: "other" }, by: 99)
    MetricCounter.add(name: "ai_tokens_total", labels: { kind: "chat", direction: "prompt" }, by: 99)

    refresh_counters

    expect(metric_value(:ai_requests_total, kind: "summary", result: "ok")).to eq(3)
    expect(metric_value(:ai_requests_total, kind: "summary", result: "invalid")).to eq(2)
    expect(metric_value(:ai_requests_total, kind: "summary", result: "truncated")).to eq(0)
    expect(metric_value(:ai_requests_total, kind: "summary", result: "other")).to be_nil
    expect(metric_value(:ai_tokens_total, kind: "summary", direction: "prompt")).to eq(120)
    expect(metric_value(:ai_tokens_total, kind: "summary", direction: "completion")).to eq(0)
    expect(metric_value(:ai_request_duration_seconds_total, kind: "summary")).to eq(1.5)
    exposition = Prometheus::Client::Formats::Text.marshal(Yabeda::Prometheus.registry)
    expect(exposition).not_to include("unknown_total", "do-not-export", 'result="other"', 'kind="chat"')
  end

  it "does not double count a second refresh and adds growth once" do
    MetricCounter.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 2)
    refresh_counters
    refresh_counters
    expect(metric_value(:ai_requests_total, kind: "summary", result: "ok")).to eq(2)

    MetricCounter.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 3)
    refresh_counters
    refresh_counters
    expect(metric_value(:ai_requests_total, kind: "summary", result: "ok")).to eq(5)
  end

  it "does not raise or decrease when a durable total is restored lower" do
    MetricCounter.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 5)
    refresh_counters
    MetricCounter.find_by!(name: "ai_requests_total").update_column(:value, 1)

    expect { refresh_counters }.not_to raise_error
    expect(metric_value(:ai_requests_total, kind: "summary", result: "ok")).to eq(5)
  end

  it "keeps previous counter values when the durable family query fails" do
    MetricCounter.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 4)
    refresh_counters
    Metrics::Cache.reset!
    allow(MetricCounter).to receive(:where).and_raise(ActiveRecord::ConnectionNotEstablished)

    expect { described_class.refresh! }.not_to raise_error
    expect(metric_value(:ai_requests_total, kind: "summary", result: "ok")).to eq(4)
  end

  def refresh_counters
    Metrics::Cache.reset!
    described_class.refresh!
  end
end
