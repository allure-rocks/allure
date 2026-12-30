# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::FormErrors::Field do
  Tag = Struct.new(:object, :method_name)

  def equipment
    Equipment.new(user: User.new).tap do |record|
      record.errors.add(:label, "bad <script>")
      record.errors.add(:equipment_type, :blank)
    end
  end

  def tag_for(record, attribute, html)
    described_class.call(html, Tag.new(record, attribute))
  end

  it "leaves labels and hidden inputs unchanged" do
    record = equipment
    label = '<label for="equipment_label">Nom</label>'
    hidden = '<input type="hidden" id="equipment_label" name="equipment[label]" value="x">'

    expect(tag_for(record, :label, label)).to eq(label)
    expect(tag_for(record, :label, hidden)).to eq(hidden)
  end

  it "adds invalid state and a tied, escaped first message without losing attributes" do
    html = '<input type="text" id="equipment_label" name="equipment[label]" class="form-control" data-test="kept" aria-describedby="hint">'

    result = tag_for(equipment, :label, html)
    page = Nokogiri::HTML5.fragment(result)
    input = page.at_css("input")
    feedback = page.at_css("div.invalid-feedback")

    expect(input["class"]).to include("form-control", "is-invalid")
    expect(input["data-test"]).to eq("kept")
    expect(input["aria-invalid"]).to eq("true")
    expect(input["aria-describedby"].split).to eq(%w[hint equipment_label_error])
    expect(feedback["id"]).to eq("equipment_label_error")
    expect(feedback.text).to include("bad <script>")
    expect(result).to include("bad &lt;script&gt;")
    expect(result).not_to include("field_with_errors")
  end

  it "handles selects and textareas" do
    record = equipment
    select = tag_for(record, :equipment_type_id, '<select id="equipment_equipment_type_id" name="equipment[equipment_type_id]"></select>')
    textarea = tag_for(record, :label, '<textarea id="equipment_label" name="equipment[label]"></textarea>')

    expect(Nokogiri::HTML5.fragment(select).at_css("select")["aria-invalid"]).to eq("true")
    expect(Nokogiri::HTML5.fragment(select).at_css("div.invalid-feedback")).to be_present
    expect(Nokogiri::HTML5.fragment(textarea).at_css("div.invalid-feedback")).to be_present
  end

  it "only marks checkboxes and radios and does not add feedback" do
    record = equipment
    checkbox = tag_for(record, :label, '<input type="checkbox" id="equipment_label" class="form-check-input">')
    radio = tag_for(record, :label, '<input type="radio" id="equipment_label" class="form-check-input">')

    [ checkbox, radio ].each do |result|
      input = Nokogiri::HTML5.fragment(result).at_css("input")
      expect(input["class"]).to include("is-invalid")
      expect(input["aria-invalid"]).to eq("true")
      expect(input["aria-describedby"]).to be_nil
      expect(result).not_to include("invalid-feedback")
    end
  end

  it "maps a belongs_to error to its foreign key field" do
    record = equipment
    result = tag_for(record, :equipment_type_id, '<select id="equipment_equipment_type_id" name="equipment[equipment_type_id]"></select>')
    input = Nokogiri::HTML5.fragment(result).at_css("select")

    expect(described_class.error?(record, :equipment_type_id)).to be(true)
    expect(input["aria-invalid"]).to eq("true")
    expect(input["aria-describedby"]).to include("equipment_equipment_type_id_error")
  end

  it "builds one linked summary entry per field and keeps distinct fieldless messages plain" do
    record = equipment
    record.errors.add(:base, "plain base")
    record.errors.add(:base, "another base")
    form = Struct.new(:object) do
      def field_id(attribute) = "equipment_#{attribute}"
    end.new(record)

    entries = Allure::FormErrors::Summary.new(form:).entries

    expect(entries.map(&:target_id)).to eq([ "equipment_label", "equipment_equipment_type_id", nil, nil ])
    expect(entries.map(&:message)).to include(a_string_including("plain base"), a_string_including("another base"))
  end

  it "omits a derived center error when a coordinate has its own error" do
    zone = PrivacyZone.new
    zone.errors.add(:latitude, :invalid)
    zone.errors.add(:center, :blank)

    entries = Allure::FormErrors::Summary.new(errors: zone.errors).entries

    expect(entries.size).to eq(1)
    expect(entries.first.message).not_to include("Centre")
  end

  it "uses an explicit target for every distinct errors-only message" do
    entries = Allure::FormErrors::Summary.new(errors: [ "first", "second", "first" ], field_ids: { file: "route-import-file" }).entries

    expect(entries.map(&:message)).to eq([ "first", "second" ])
    expect(entries.map(&:target_id)).to eq([ "route-import-file", "route-import-file" ])
  end
end
