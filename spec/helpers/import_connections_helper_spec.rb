# frozen_string_literal: true

require "rails_helper"

RSpec.describe ImportConnectionsHelper do
  def connection_with(workouts:, equipments:)
    instance_double(ImportConnection,
      workouts: double(count: workouts),
      equipments: double(count: equipments))
  end

  describe "#connection_imported_counts" do
    it "names both imported workouts and equipment items" do
      connection = connection_with(workouts: 2, equipments: 1)
      expected = [
        I18n.t("settings.connections.imported_parts.workouts.other", count: 2),
        I18n.t("settings.connections.imported_parts.equipments.one")
      ].join(", ")

      expect(helper.connection_imported_counts(connection)).to eq(expected)
    end

    it "leaves out the count that is zero" do
      connection = connection_with(workouts: 1, equipments: 0)

      expect(helper.connection_imported_counts(connection))
        .to eq(I18n.t("settings.connections.imported_parts.workouts.one"))
    end

    it "uses the zero workout message when both counts are zero" do
      connection = connection_with(workouts: 0, equipments: 0)

      expect(helper.connection_imported_counts(connection))
        .to eq(I18n.t("settings.connections.imported_workouts", count: 0))
    end
  end
end
