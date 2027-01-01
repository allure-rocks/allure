# frozen_string_literal: true

require "rails_helper"

RSpec.describe MetricCounter do
  it "accumulates a total with one atomic upsert" do
    described_class.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 2)
    described_class.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 3)

    expect(described_class.count).to eq(1)
    expect(described_class.first.value).to eq(5)
  end

  it "keeps separate label sets" do
    described_class.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 2)
    described_class.add(name: "ai_requests_total", labels: { kind: "summary", result: "invalid" }, by: 3)

    expect(described_class.count).to eq(2)
    expect(described_class.find_by(labels: { kind: "summary", result: "ok" }).value).to eq(2)
    expect(described_class.find_by(labels: { kind: "summary", result: "invalid" }).value).to eq(3)
  end

  it "normalizes key order and symbol or string keys" do
    described_class.add(name: "ai_requests_total", labels: { kind: "summary", result: "ok" }, by: 1)
    described_class.add(name: "ai_requests_total", labels: { "result" => "ok", :kind => "summary" }, by: 2)

    expect(described_class.count).to eq(1)
    expect(described_class.first.labels).to eq({ "kind" => "summary", "result" => "ok" })
    expect(described_class.first.value).to eq(3)
  end

  it "enforces the non-negative database constraint" do
    counter = described_class.create!(name: "ai_requests_total", labels: {}, value: 1)

    expect { counter.update_column(:value, -1) }
      .to raise_error(ActiveRecord::StatementInvalid, /metric_counters_value_nonnegative/)
  end
end
