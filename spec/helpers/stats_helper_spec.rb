# frozen_string_literal: true

require "rails_helper"

RSpec.describe StatsHelper do
  it "formats workout and calorie totals in the reader's locale and missing values as a dash" do
    I18n.with_locale(:fr) do
      expect(helper.format_stat_value(:total_workouts, 15_081)).to eq("15\u202F081")
      expect(helper.format_stat_value(:total_calories, 15_081)).to eq("15\u202F081")
      expect(helper.format_stat_value(:total_workouts, nil)).to eq("—")
      expect(helper.format_stat_value(:total_calories, nil)).to eq("—")
    end
  end
end
