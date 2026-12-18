# frozen_string_literal: true

require "rails_helper"

RSpec.describe "dip test interactions" do
  let(:interactions) { YAML.safe_load_file(Rails.root.join("dip.yml")).fetch("interaction") }

  it "pins RSpec and test-database preparation to the test database" do
    %w[rspec prepare_test_db].each do |name|
      environment = interactions.fetch(name).fetch("environment")
      expect(environment.fetch("RAILS_ENV")).to eq("test")
      expect(URI.parse(environment.fetch("DATABASE_URL")).path).to eq("/allure_test"), name
    end
  end
end
