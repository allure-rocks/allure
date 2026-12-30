# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Delimited counts" do # rubocop:disable RSpec/DescribeClass
  {
    fr: "1\u202F220 activités concernées.",
    en: "1,220 workouts concerned.",
    de: "1.220 Aktivitäten betroffen.",
    es: "1.220 actividades afectadas.",
    nl: "1.220 activiteiten betrokken."
  }.each do |locale, expected|
    it "separates the thousands in #{locale}" do
      expect(I18n.t("settings.data.count", locale:, count: 1220)).to eq(expected)
    end
  end

  it "leaves 999 unchanged" do
    expect(I18n.t("settings.data.count", locale: :en, count: 999)).to eq("999 workouts concerned.")
  end

  it "keeps 1 in the singular" do
    expect(I18n.t("settings.data.count", locale: :en, count: 1)).to eq("1 workout concerned.")
  end

  it "leaves a count already given as a string unchanged" do
    expect(I18n.t("settings.data.count", locale: :en, count: "1220")).to eq("1220 workouts concerned.")
  end

  it "leaves floats unchanged" do
    expect(I18n.t("settings.data.count", locale: :en, count: 1220.5)).to eq("1220.5 workouts concerned.")
  end

  it "handles negative counts without changing the caller's hash" do
    values = { count: -1220 }

    expect(I18n.t("settings.data.count", locale: :en, **values)).to eq("-1,220 workouts concerned.")
    expect(values).to eq(count: -1220)
  end
end
