# frozen_string_literal: true

require "rails_helper"

# French punctuation must stay with its word on narrow screens. YAML is read as
# nodes so keys, comments and machine formats are never mistaken for copy.
RSpec.describe "French typography" do # rubocop:disable RSpec/DescribeClass
  def mask_non_text(text)
    text.gsub(/<%.*?%>|<!--.*?-->|<\/?[A-Za-z][^>]*>|%\{[^}]*\}|https?:\/\/\S+/m) do |match|
      match.gsub(/[^\n]/, "x")
    end
  end

  def visible_offenses(text, first_line:)
    masked = mask_non_text(text)
    masked.to_enum(:scan, / (?=[;:!?»])|« /).map do
      match = Regexp.last_match
      [ first_line + masked[0...match.begin(0)].count("\n"), match[0] ]
    end
  end

  def yaml_offenses(path)
    document = YAML.parse(path.read)
    root = document.root.children.each_slice(2).find { |key, _value| key.value == "fr" }&.last
    return [] unless root

    offenses = []
    walk = lambda do |node, key_path|
      case node
      when Psych::Nodes::Mapping
        node.children.each_slice(2) { |key, value| walk.call(value, key_path + [ key.value ]) }
      when Psych::Nodes::Sequence
        node.children.each_with_index { |value, index| walk.call(value, key_path + [ index.to_s ]) }
      when Psych::Nodes::Scalar
        next if key_path.any? { |part| %w[formats month_names abbr_month_names day_names abbr_day_names].include?(part) }
        next if node.value.match?(/<%|class=|href=|src=|https?:\/\//)

        first_line = node.start_line + 1
        first_line += 1 if node.style == "|" || node.style == ">"
        visible_offenses(node.value, first_line:).each do |line, space|
          offenses << "#{path.relative_path_from(Rails.root)}:#{line}: #{key_path.join('.')}: #{space.inspect}"
        end
      end
    end
    walk.call(root, [ "fr" ])
    offenses
  end

  def erb_offenses(path)
    visible_offenses(path.read, first_line: 1).map do |line, space|
      "#{path.relative_path_from(Rails.root)}:#{line}: #{space.inspect}"
    end
  end

  it "keeps ordinary spaces out of French punctuation" do
    yaml_files = [
      Rails.root.join("config/locales/fr.yml"),
      Rails.root.join("devtools/config/locales/fr.yml"),
      Rails.root.join("config/release_notes.yml")
    ]
    help_files = Dir[Rails.root.join("app/views/help/topics/*.fr.html.erb")].sort.map { Pathname(it) }
    offenses = yaml_files.flat_map { yaml_offenses(it) } + help_files.flat_map { erb_offenses(it) }

    expect(offenses).to eq([])
  end
end
