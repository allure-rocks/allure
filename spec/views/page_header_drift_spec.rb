# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Page header drift" do
  it "allows content_for :page_header only in the shared partial" do
    roots = [ Rails.root.join("app/views"), Rails.root.join("devtools/app/views") ]
    offenders = roots.flat_map do |root|
      Dir.glob(root.join("**/*.erb")).select do |path|
        File.read(path).include?("content_for :page_header")
      end
    end

    expect(offenders).to eq([ Rails.root.join("app/views/shared/_page_header.html.erb").to_s ])
  end
end
