# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Form attribute names" do # rubocop:disable RSpec/DescribeClass
  # Direct form.label attributes, plus the explicitly required description and
  # delay names. Radio/checkbox-only controls without a form.label are covered
  # by their own labels rather than duplicated here. WebhookEndpoint has no
  # name column, so no name translation is invented for it.
  FORM_ATTRIBUTES = {
    User => %i[username email_address display_name password password_confirmation current_password bio avatar locale track_smoothing_level week_start],
    Equipment => %i[equipment_type label description],
    PublishingProfile => %i[name audience description publish_delay_seconds],
    WebhookEndpoint => %i[url description events active],
    WorkoutImportBatch => %i[title sport_id notes source_files],
    CourseCatalog => %i[name description attribution platform],
    Segment => %i[name description match_tolerance_meters sport_id visibility source_start_index source_end_index kind active],
    Workout => %i[sport_id title description notes],
    ImportConnection => %i[fallback_sport_id],
    PrivacyZone => %i[name latitude longitude radius_meters active center]
  }.freeze

  EXACT_LABELS = {
    User => {
      username: "registrations.new.username", email_address: "registrations.new.email",
      display_name: "registrations.new.display_name", password: "registrations.new.password",
      current_password: "settings.security.password.current", bio: "settings.profile.bio",
      locale: "settings.appearance.locale_label",
      track_smoothing_level: "settings.appearance.smoothing_level_label", week_start: "settings.units.week_start"
    },
    Equipment => {
      equipment_type: "equipments.form.equipment_type", label: "equipments.form.label",
      description: "equipments.form.description"
    },
    PublishingProfile => {
      name: "publishing_profiles.form.name", audience: "publishing_profiles.form.audience",
      description: "publishing_profiles.settings.description",
      publish_delay_seconds: "publishing_profiles.form.delay_label"
    },
    CourseCatalog => {
      name: "admin.catalogs.form.name", description: "admin.catalogs.form.description",
      attribution: "admin.catalogs.form.attribution", platform: "admin.catalogs.form.place"
    },
    WorkoutImportBatch => {
      title: "workouts.form.title", sport_id: "workouts.form.sport_fallback"
    },
    Segment => {
      sport_id: "segments.form.sport",
      source_start_index: "segments.form.selection_start", source_end_index: "segments.form.selection_end",
      kind: "admin.catalogs.courses.kind"
    },
    Workout => { sport_id: "workouts.form.sport" },
    ImportConnection => { fallback_sport_id: "settings.connections.preferences.fallback_sport" }
  }.freeze

  # These screen labels are instructions, not nouns. Error messages need the
  # noun so that a confirmation or an instruction is not repeated as a subject.
  JUSTIFIED_NOUN_LABELS = {
    User => {
      password_confirmation: {
        fr: "Confirmation du mot de passe", en: "Password confirmation",
        de: "Passwortbestätigung", es: "Confirmación de la contraseña", nl: "Wachtwoordbevestiging"
      },
      avatar: { fr: "Avatar", en: "Avatar", de: "Avatar", es: "Avatar", nl: "Avatar" }
    },
    Segment => {
      visibility: {
        fr: "Visibilité", en: "Visibility", de: "Sichtbarkeit", es: "Visibilidad", nl: "Zichtbaarheid"
      }
    },
    PrivacyZone => {
      center: { fr: "Centre", en: "Centre", de: "Mittelpunkt", es: "Centro", nl: "Middelpunt" }
    }
  }.freeze

  def missing_names
    User::LOCALES.flat_map do |locale|
      FORM_ATTRIBUTES.flat_map do |model, attributes|
        attributes.filter_map do |attribute|
          key = "activerecord.attributes.#{model.model_name.i18n_key}.#{attribute}"
          "#{locale}:#{key}" unless I18n.exists?(key, locale)
        end
      end
    end
  end

  it "has a translated name for every listed form attribute in every locale" do
    expect(missing_names).to eq([])
  end

  it "uses the exact screen label for each added attribute" do
    User::LOCALES.each do |locale|
      EXACT_LABELS.each do |model, attributes|
        attributes.each do |attribute, label_key|
          expect(model.human_attribute_name(attribute, locale:)).to eq(I18n.t(label_key, locale:)),
            "#{locale}: #{model.model_name.i18n_key}.#{attribute}"
        end
      end
    end
  end

  it "uses nouns for the justified instruction-label exceptions" do
    User::LOCALES.each do |locale|
      JUSTIFIED_NOUN_LABELS.each do |model, attributes|
        attributes.each do |attribute, labels|
          expect(model.human_attribute_name(attribute, locale:)).to eq(labels.fetch(locale.to_sym)),
            "#{locale}: #{model.model_name.i18n_key}.#{attribute}"
        end
      end
    end
  end

  it "uses the center noun in a standalone summary without a link" do
    I18n.with_locale(:fr) do
      zone = PrivacyZone.new
      zone.errors.add(:center, :blank)

      entry = Allure::FormErrors::Summary.new(errors: zone.errors).entries.sole

      expect(entry.message).to eq("Centre est obligatoire")
      expect(entry.target_id).to be_nil
    end
  end

  it "can detect a missing translation" do
    allow(I18n).to receive(:exists?).and_call_original
    allow(I18n).to receive(:exists?).with("activerecord.attributes.user.username", "fr").and_return(false)

    expect(missing_names).to include("fr:activerecord.attributes.user.username")
  end
end
