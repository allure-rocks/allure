# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Empty state partial usage" do
  EMPTY_STATE_EXCEPTIONS = {
    "app/views/errors/show.html.erb" => "The error page has its own empty-header and heading contract",
    "app/views/styleguide/show.html.erb" => "Guide-only legacy samples; the new samples use the partial"
  }.freeze

  it "does not write class=empty in a member view outside the shared partial" do
    files = Dir.glob("app/views/**/*.erb").reject do |path|
      path == "app/views/shared/_empty.html.erb" || path.start_with?("app/views/admin/") || EMPTY_STATE_EXCEPTIONS.key?(path)
    end

    offenders = files.select { |path| File.read(path).match?(/class="empty(?:\s|\")/) }

    expect(offenders).to eq([])
  end
end
