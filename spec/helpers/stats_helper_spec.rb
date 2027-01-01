# frozen_string_literal: true

require "rails_helper"

RSpec.describe StatsHelper do
  before { helper.define_singleton_method(:current_user) { nil } }

  it "formats workout and calorie totals in the reader's locale and missing values as a dash" do
    I18n.with_locale(:fr) do
      expect(helper.format_stat_value(:total_workouts, 15_081)).to eq("15\u202F081")
      expect(helper.format_stat_value(:total_calories, 15_081)).to eq("15\u202F081")
      expect(helper.format_stat_value(:total_workouts, nil)).to eq("—")
      expect(helper.format_stat_value(:total_calories, nil)).to eq("—")
    end
  end

  it "dashes unmeasured distance-derived figures but keeps measured elevation zero" do
    row = { total_distance: 0 }

    expect(helper.format_stat_value(:total_distance, 0)).to eq("—")
    expect(helper.format_stat_value(:average_distance, 0)).to eq("—")
    expect(helper.format_stat_value(:average_speed, 0, row:)).to eq("—")
    expect(helper.format_stat_value(:average_pace, 0, row:)).to eq("—")
    expect(helper.format_stat_value(:total_ascent, 0)).to eq("0 m")
    expect(helper.format_stat_value(:total_descent, 0)).to eq("0 m")
  end

  it "dashes calories only when the HTML row proves that none was recorded" do
    expect(helper.format_stat_value(:total_calories, 0, row: { calories_recorded: 0 })).to eq("—")
    expect(helper.format_stat_value(:total_calories, 0, row: { calories_recorded: 2 })).to eq("0")
    expect(helper.format_stat_value(:total_calories, 0, row: {})).to eq("0")
  end
end
