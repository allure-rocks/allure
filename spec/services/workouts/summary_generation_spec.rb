# frozen_string_literal: true

require "rails_helper"

RSpec.describe Workouts::SummaryGeneration do
  let(:fact) do
    Allure::Insights::Fact.new(
      id: "baseline:distance", kind: "baseline", display: "250 m", value: 250.0, unit: "m",
      direction: nil, sentiment: nil, weight: 1.0, source: "workout"
    )
  end
  let(:snapshot) do
    Workouts::SummaryFacts::Snapshot.new(
      facts: [ fact ], digest: "digest", locale: "en", unit_system: "metric", course: nil, sport_slug: "running"
    )
  end
  let(:prompt) { Allure::Insights::Prompt.new(facts: [ fact ], locale: :en, sport: "running") }
  let(:client) { instance_double(Allure::Assistant::Client, reasoning?: true) }

  def result(content, finish_reason: "stop", calls: 1, prompt_tokens: 100, completion_tokens: 40)
    Allure::Assistant::Client::Result.new(
      content:, model: "qwen", usage: { prompt_tokens:, completion_tokens: }, calls:, prompt_only: true,
      reasoning: nil, finish_reason:
    )
  end

  def valid_answer
    JSON.generate(
      "title" => "Le tour",
      "sentences" => [ { "text" => "Vous avez parcouru 250 m.", "fact_ids" => [ "baseline:distance" ] } ]
    )
  end

  def invented_answer
    JSON.generate(
      "title" => "Le tour",
      "sentences" => [ { "text" => "Vous avez parcouru 300 m.", "fact_ids" => [ "baseline:distance" ] } ]
    )
  end

  it "exposes per-attempt accounting and keeps the verification block" do
    allow(client).to receive(:complete).and_return(
      result(invented_answer, prompt_tokens: 120, completion_tokens: 40),
      result(valid_answer, finish_reason: "length", prompt_tokens: 80, completion_tokens: 20)
    )
    callback_attempts = []
    block_results = []

    outcome = described_class.new.call(
      snapshot, prompt:, client:, on_attempt: ->(attempt) { callback_attempts << attempt }
    ) { |verified| block_results << verified }

    expect(outcome.attempts.map(&:result)).to eq(%w[invalid ok])
    expect(outcome.attempts.map { |attempt| [ attempt.calls, attempt.prompt_tokens, attempt.completion_tokens ] }).to eq(
      [ [ 1, 120, 40 ], [ 1, 80, 20 ] ]
    )
    expect(outcome.attempts.map(&:duration)).to all(be_a(Numeric))
    expect(outcome.attempts.map(&:duration).min).to be >= 0
    expect(outcome.calls).to eq(2)
    expect(outcome.prompt_tokens).to eq(200)
    expect(outcome.completion_tokens).to eq(60)
    expect(outcome.attempts).to eq(callback_attempts)
    expect(block_results.map { |verified| verified&.valid? }).to eq([ false, true ])
  end

  it "includes malformed calls and usage in the outcome totals" do
    error = Allure::Assistant::Client::MalformedResponseError.new(
      "the answer carries no content", calls: 2, usage: { prompt_tokens: 120, completion_tokens: 40 },
      finish_reason: "length"
    )
    responses = [ -> { raise error }, -> { result(valid_answer, prompt_tokens: 80, completion_tokens: 20) } ]
    allow(client).to receive(:complete) { responses.shift.call }

    outcome = described_class.new.call(snapshot, prompt:, client:)

    expect(outcome.attempts.map(&:result)).to eq(%w[truncated ok])
    expect(outcome.calls).to eq(3)
    expect(outcome.prompt_tokens).to eq(200)
    expect(outcome.completion_tokens).to eq(60)
  end
end
