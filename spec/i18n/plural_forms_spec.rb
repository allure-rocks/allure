# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Plural forms" do # rubocop:disable RSpec/DescribeClass
  roots = {
    "application" => Rails.root.join("config/locales"),
    "devtools" => Rails.root.join("devtools/config/locales")
  }.freeze

  flatten = lambda do |value, prefix = nil|
    case value
    when Hash
      value.flat_map do |key, child|
        flatten.call(child, [ prefix, key ].compact.join("."))
      end
    when Array
      value.each_with_index.flat_map do |child, index|
        flatten.call(child, [ prefix, index ].compact.join("."))
      end
    else
      [ [ prefix, value ] ]
    end
  end

  load_locale = lambda do |root, locale|
    path = root.join("#{locale}.yml")
    raise "#{path.relative_path_from(Rails.root)} is missing" unless path.exist?

    document = YAML.load_file(path, aliases: true)
    raise "#{path.relative_path_from(Rails.root)} must have the single root #{locale}" unless document.keys == [ locale ]

    document.fetch(locale)
  end

  roots.each do |name, root|
    context "with the #{name} locale files" do
      User::LOCALES.each do |locale|
        it "writes counts in the singular or the plural in #{locale}" do
          # A count is written in the singular or the plural, never « activité(s) » (DESIGN.md §3.5).
          failures = flatten.call(load_locale.call(root, locale)).filter_map do |key, text|
            next unless text.is_a?(String) && text.match?(/\p{L}\(/)

            "#{key}: #{text}"
          end

          expect(failures).to eq([])
        end
      end
    end
  end
end
