# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::EquipmentPalette do
  it "maps every seeded equipment type and defaults unknown types" do
    expect(described_class::ICONS.keys).to match_array(
      %w[bike bike_trainer board kayak_boat misc paddle racket skates shoes skis snowshoes]
    )
    expect(described_class.icon_for("bike")).to eq("bike")
    expect(described_class.icon_for("snowshoes")).to eq("snowboarding")
    expect(described_class.icon_for("unknown")).to eq("package")
  end
end
