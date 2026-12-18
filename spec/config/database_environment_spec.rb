# frozen_string_literal: true

require "rails_helper"

RSpec.describe "The test database connection" do
  it "never runs the suite against the development database" do
    expect(ActiveRecord::Base.connection_db_config.database).to eq("allure_test")
  end
end
