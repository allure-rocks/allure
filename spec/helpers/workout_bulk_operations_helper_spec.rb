# frozen_string_literal: true

require "rails_helper"

RSpec.describe WorkoutBulkOperationsHelper do
  describe "#bulk_operation_summary" do
    it "writes what a sport change did without its zeros" do
      counts = { "modified" => 45, "skipped" => 3 }

      expect(helper.bulk_operation_summary("sport_change", counts)).to eq("45 activités modifiées, 3 ignorées")
    end

    it "uses the deletion verb for one activity" do
      expect(helper.bulk_operation_summary("delete", { "modified" => 1 })).to eq("1 activité supprimée")
    end

    it "says nothing was deleted before naming a failure" do
      counts = { "modified" => 0, "failed" => 1 }

      expect(helper.bulk_operation_summary("delete", counts)).to eq("Aucune activité supprimée, 1 échouée")
    end

    it "says no activity changed when every count is zero" do
      expect(helper.bulk_operation_summary("sport_change", {})).to eq("Aucune activité modifiée")
    end
  end

  describe "#bulk_item_status_badge" do
    it "keeps modified for a sport change and uses deleted for a deletion with the same style" do
      sport = Nokogiri::HTML.fragment(helper.bulk_item_status_badge("modified", "sport_change")).at_css(".badge")
      deleted = Nokogiri::HTML.fragment(helper.bulk_item_status_badge("modified", "delete")).at_css(".badge")

      expect(sport.text).to eq("Modifiée")
      expect(deleted.text).to eq("Supprimée")
      expect(deleted["class"]).to eq(sport["class"])
      expect(deleted.at_css(".ti")["class"]).to eq(sport.at_css(".ti")["class"])
    end
  end
end
