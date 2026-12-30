# frozen_string_literal: true

require "rails_helper"

RSpec.describe WorkoutImportsHelper do
  describe "#import_batch_summary" do
    it "names one imported workout" do
      batch = create(:workout_import_batch, imported_entries: 1)

      expect(helper.import_batch_summary(batch)).to eq(I18n.t("workouts.batch_import.status.parts.imported.one"))
    end

    it "joins several imported workouts with a duplicate" do
      batch = create(:workout_import_batch, imported_entries: 3, duplicate_entries: 1)
      expected = [
        I18n.t("workouts.batch_import.status.parts.imported.other", count: 3),
        I18n.t("workouts.batch_import.status.parts.duplicates.one")
      ].join(", ")

      expect(helper.import_batch_summary(batch)).to eq(expected)
    end

    it "says nothing was imported before naming duplicates" do
      batch = create(:workout_import_batch, imported_entries: 0, duplicate_entries: 2)
      expected = [
        I18n.t("workouts.batch_import.status.nothing_imported"),
        I18n.t("workouts.batch_import.status.parts.duplicates.other", count: 2)
      ].join(", ")

      expect(helper.import_batch_summary(batch)).to eq(expected)
    end

    it "says nothing was imported when every count is zero" do
      batch = create(:workout_import_batch)

      expect(helper.import_batch_summary(batch)).to eq(I18n.t("workouts.batch_import.status.nothing_imported"))
    end
  end

  describe "#import_batch_photo_line" do
    it "leaves out attached photos when their count is zero" do
      batch = create(:workout_import_batch)
      entries = [ create(:workout_import_entry, batch:, metadata: { "photos" => 0, "photos_missing" => 2, "photos_refused" => 1 }) ]
      expected = [
        I18n.t("workouts.batch_import.status.photos_missing", count: 2),
        I18n.t("workouts.batch_import.status.photos_refused", count: 1)
      ].join(" · ")

      expect(helper.import_batch_photo_line(entries)).to eq(expected)
    end
  end
end
