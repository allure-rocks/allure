# frozen_string_literal: true

require "rails_helper"

# Work in progress is a state: it is blue, never the brand colour
# (DESIGN.md §5.2 and §5.4).
RSpec.describe "State badge colours" do
  def classes(style)
    Array(style).first
  end

  it "keeps the brand colour out of every state map" do
    maps = [
      WorkoutImportsHelper::BATCH_STATUS_STYLES,
      WorkoutImportsHelper::ENTRY_STATUS_STYLES,
      WorkoutBulkOperationsHelper::OPERATION_STATUS_STYLES,
      WorkoutBulkOperationsHelper::ITEM_STATUS_STYLES,
      ImportConnectionsHelper::STATE_STYLES
    ]

    expect(maps.flat_map(&:values).map { |style| classes(style) }).not_to include("bg-primary-lt")
  end

  it "shows work in progress in blue" do
    in_progress = [
      WorkoutImportsHelper::BATCH_STATUS_STYLES.fetch("processing"),
      WorkoutImportsHelper::ENTRY_STATUS_STYLES.fetch("processing"),
      WorkoutBulkOperationsHelper::OPERATION_STATUS_STYLES.fetch("processing"),
      *ImportConnectionsHelper::STATE_STYLES.values_at("pending", "mfa_pending")
    ]

    expect(in_progress.map { |style| classes(style) }).to all(eq("bg-info-lt"))
  end
end
