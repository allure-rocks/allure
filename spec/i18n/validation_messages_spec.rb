# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Validation messages" do # rubocop:disable RSpec/DescribeClass
  flatten = lambda do |hash, prefix = nil|
    hash.each_with_object({}) do |(key, value), flat|
      path = [ prefix, key ].compact.join(".")
      value.is_a?(Hash) ? flat.merge!(flatten.call(value, path)) : flat[path] = value
    end
  end

  default_messages = {
    "activemodel" => "active_model",
    "activerecord" => "active_record"
  }.each_with_object({}) do |(gem, directory), messages|
    specification = Gem::Specification.find_by_name(gem)
    path = File.join(specification.full_gem_path, "lib", directory, "locale", "en.yml")
    document = YAML.load_file(path, aliases: true).fetch("en")
    messages.merge!(flatten.call(document))
  end.select { |key, _value| key.start_with?("errors.", "activerecord.errors.") }

  variables = ->(value) { value.to_s.scan(/%\{(\w+)\}/).flatten.sort }

  User::LOCALES.each do |locale|
    it "ships every Rails default error message and interpolation variable in #{locale}" do
      path = Rails.root.join("config/locales/#{locale}.yml")
      document = YAML.load_file(path, aliases: true).fetch(locale)
      translated = flatten.call(document)
      missing = default_messages.keys - translated.keys
      mismatches = default_messages.filter_map do |key, value|
        next unless translated.key?(key)
        next if variables.call(value) == variables.call(translated[key])

        "#{key}: #{variables.call(value).inspect} vs #{variables.call(translated[key]).inspect}"
      end

      expect(missing: missing.sort, interpolation: mismatches).to eq(missing: [], interpolation: [])
    end
  end

  {
    "fr" => "Rayon doit être compris entre 1 et 10\u202F000 mètres",
    "en" => "Radius must be between 1 and 10,000 metres",
    "de" => "Radius muss zwischen 1 und 10.000 Metern liegen",
    "es" => "Radio debe estar entre 1 y 10.000 metros",
    "nl" => "Straal moet tussen 1 en 10.000 meter liggen"
  }.each do |locale, expected|
    it "formats the privacy-zone radius bounds in #{locale}" do
      I18n.with_locale(locale) do
        zone = build(:privacy_zone, radius_meters: PrivacyZone::RADIUS_RANGE.end + 1)

        expect(zone).not_to be_valid
        messages = zone.errors.full_messages_for(:radius_meters)
        expect(messages).to eq([ expected ])
        expect(messages.join).not_to match(/1\.\.10000|must be in/)
      end
    end
  end

  it "keeps non-numeric and non-integer messages distinct from the range message" do
    I18n.with_locale(:fr) do
      decimal = build(:privacy_zone, radius_meters: 100.5)
      text = build(:privacy_zone, radius_meters: "abc")

      expect(decimal).not_to be_valid
      expect(text).not_to be_valid
      expect(decimal.errors.full_messages_for(:radius_meters)).to eq([ "Rayon doit être un nombre entier" ])
      expect(text.errors.full_messages_for(:radius_meters)).to eq([ "Rayon n'est pas un nombre" ])
    end
  end

  {
    "fr" => "Type doit être choisi",
    "en" => "Type must be selected",
    "de" => "Typ muss ausgewählt werden",
    "es" => "Tipo debe seleccionarse",
    "nl" => "Type moet worden geselecteerd"
  }.each do |locale, expected|
    it "uses the import's sport wording for a missing equipment type in #{locale}" do
      I18n.with_locale(locale) do
        equipment = build(:equipment, equipment_type: nil)

        expect(equipment).not_to be_valid
        expect(equipment.errors.full_messages_for(:equipment_type)).to eq([ expected ])
        expect(expected).to end_with(I18n.t("workouts.import.errors.missing_sport", locale:))
      end
    end
  end

  it "uses one blank error for each empty member name" do
    I18n.with_locale(:fr) do
      records = [
        build(:equipment, label: ""),
        build(:segment, name: ""),
        build(:publishing_profile, name: "")
      ]

      records.each do |record|
        expect(record).not_to be_valid
        expect(record.errors.full_messages_for(record.is_a?(Equipment) ? :label : :name)).to eq([ "Nom est obligatoire" ])
      end
    end
  end

  it "keeps the existing maximum lengths for member names" do
    expect(build(:equipment, label: "x" * 50)).to be_valid
    expect(build(:segment, name: "x" * 120)).to be_valid
    expect(build(:publishing_profile, name: "x" * 120)).to be_valid
  end

  it "formats both member-facing heart-rate ranges" do
    I18n.with_locale(:fr) do
      user = build(:user,
                   max_heart_rate: User::MAX_HEART_RATE_RANGE.end + 1,
                   resting_heart_rate: User::RESTING_HEART_RATE_RANGE.begin - 1)

      expect(user).not_to be_valid
      expect(user.errors.full_messages_for(:max_heart_rate)).to eq([
        "Fréquence cardiaque maximale doit être comprise entre 100 et 220 bpm"
      ])
      expect(user.errors.full_messages_for(:resting_heart_rate)).to eq([
        "Fréquence cardiaque de repos doit être comprise entre 25 et 120 bpm"
      ])
    end
  end
end
