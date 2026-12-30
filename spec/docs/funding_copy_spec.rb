# frozen_string_literal: true

require "rails_helper"

# The funding wording is mandatory (DESIGN.md §19.37): the page and the
# contract change together.
RSpec.describe "Design reference: funding copy" do
  let(:section) do
    design = Rails.root.join("docs/dev/DESIGN.md").read
    body = design[/^### 19\.37 .*?(?=^### )/m].to_s
    body.gsub(/^> ?/, "").gsub(/[ \t\r\n]+/, " ").strip
  end

  # The delimiters are part of the match: a truncated text is still a substring.
  def quoted(text, locale)
    text = text.gsub(/[ \t\r\n]+/, " ").strip
    return %("#{text}") if locale.to_sym == :en
    return "«\u00A0#{text}\u00A0»" if locale.to_sym == :fr

    "« #{text} »"
  end

  I18n.available_locales.each do |locale|
    it "quotes the automatic renewal text in #{locale}" do
      expect(section).to include(quoted(I18n.t("funding.automatic_renewal", locale:), locale))
    end
  end

  %i[fr en].each do |locale|
    it "quotes the manual flow as the page shows it in #{locale}" do
      shown = I18n.t(%w[funding.explanation funding.manual_confirmation], locale:).join(" ")
      expect(section).to include(quoted(shown, locale))
    end
  end
end
