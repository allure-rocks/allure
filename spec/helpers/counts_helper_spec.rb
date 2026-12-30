# frozen_string_literal: true

require "rails_helper"

RSpec.describe CountsHelper do
  describe "#counted_parts" do
    it "uses the singular form for one" do
      expect(helper.counted_parts("route_imports.confirm.parts", created: 1, unchanged: 0))
        .to eq(I18n.t("route_imports.confirm.parts.created.one"))
    end

    it "uses the plural form and joins the non-zero parts" do
      expected = [
        I18n.t("route_imports.confirm.parts.created.other", count: 2),
        I18n.t("route_imports.confirm.parts.unchanged.one")
      ].join(", ")

      expect(helper.counted_parts("route_imports.confirm.parts", created: 2, unchanged: 1)).to eq(expected)
    end

    it "leaves zero counts out" do
      expect(helper.counted_parts("route_imports.confirm.parts", created: 0, unchanged: 2))
        .to eq(I18n.t("route_imports.confirm.parts.unchanged.other", count: 2))
    end

    it "returns an empty string when everything is zero" do
      expect(helper.counted_parts("route_imports.confirm.parts", created: 0, unchanged: 0)).to eq("")
    end
  end
end
