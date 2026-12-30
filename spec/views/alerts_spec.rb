# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Inline alert partial usage" do
  ALERT_EXCEPTIONS = {
    "app/views/admin/catalog_imports/preview.html.erb" => "Operator-only catalog import review",
    "app/views/admin/catalogs/show.html.erb" => "Operator-only catalog details",
    "app/views/admin/imports/show.html.erb" => "Operator-only import status"
  }.freeze

  it "does not write class=alert in a member view outside the shared partial" do
    files = Dir.glob("app/views/**/*.erb").reject do |path|
      path == "app/views/shared/_alert.html.erb" || ALERT_EXCEPTIONS.key?(path)
    end

    offenders = files.select { |path| File.read(path).match?(/class="alert\s/) }

    expect(offenders).to eq([])
  end
end
