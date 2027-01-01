# frozen_string_literal: true

require "rails_helper"

RSpec.describe YearReviewsHelper do
  before { helper.extend(WorkoutsHelper) }

  def sentence(ratio, key: :grand_canyon, locale: :en)
    comparison = Allure::Stats::ReferenceComparisons::Comparison.new(key:, ratio:, reference_meters: 1.0)
    I18n.with_locale(locale) { helper.year_review_reference_comparison(comparison) }
  end

  ratios = [ 0.3, 0.97, 1.0, 1.5, 2.0, 2.05, 7.8, 1_234.4 ]
  {
    fr: [
      "Cela fait 30\u202F% de la longueur du Grand Canyon.",
      "Vous avez parcouru presque toute la longueur du Grand Canyon.",
      "C’est toute la longueur du Grand Canyon, d’un bout à l’autre.",
      "Vous avez parcouru 1,5 fois la longueur du Grand Canyon.",
      "Vous avez parcouru la longueur du Grand Canyon, aller et retour.",
      "Vous avez parcouru un peu plus de deux fois la longueur du Grand Canyon.",
      "Vous avez parcouru 7,8 fois la longueur du Grand Canyon.",
      "Vous avez parcouru 1\u202F234 fois la longueur du Grand Canyon."
    ],
    en: [
      "That is 30% of the way from one end of the Grand Canyon to the other.",
      "That is the Grand Canyon, from one end to very nearly the other.",
      "That is the Grand Canyon, from one end to the other.",
      "Your year would stretch the length of the Grand Canyon 1.5 times.",
      "That is the Grand Canyon, end to end and all the way back.",
      "Your year would stretch the length of the Grand Canyon just over twice.",
      "Your year would stretch the length of the Grand Canyon 7.8 times.",
      "Your year would stretch the length of the Grand Canyon 1,234 times."
    ],
    de: [
      "Das sind 30% der Länge des Grand Canyon.",
      "Du hast fast die ganze Länge des Grand Canyon zurückgelegt.",
      "Du hast die ganze Länge des Grand Canyon zurückgelegt, von einem Ende zum anderen.",
      "Du hast 1,5-mal die Länge des Grand Canyon zurückgelegt.",
      "Du hast die Länge des Grand Canyon zurückgelegt, hin und zurück.",
      "Du hast gut zweimal die Länge des Grand Canyon zurückgelegt.",
      "Du hast 7,8-mal die Länge des Grand Canyon zurückgelegt.",
      "Du hast 1.234-mal die Länge des Grand Canyon zurückgelegt."
    ],
    es: [
      "Eso es el 30% de la longitud del Gran Cañón.",
      "Has recorrido casi toda la longitud del Gran Cañón.",
      "Has recorrido toda la longitud del Gran Cañón, de punta a punta.",
      "Has recorrido 1,5 veces la longitud del Gran Cañón.",
      "Has recorrido la longitud del Gran Cañón, ida y vuelta.",
      "Has recorrido algo más de dos veces la longitud del Gran Cañón.",
      "Has recorrido 7,8 veces la longitud del Gran Cañón.",
      "Has recorrido 1.234 veces la longitud del Gran Cañón."
    ],
    nl: [
      "Dat is 30% van de lengte van de Grand Canyon.",
      "Je hebt bijna de hele lengte van de Grand Canyon afgelegd.",
      "Je hebt de hele lengte van de Grand Canyon afgelegd, van begin tot eind.",
      "Je hebt 1,5 keer de lengte van de Grand Canyon afgelegd.",
      "Je hebt de lengte van de Grand Canyon afgelegd, heen en terug.",
      "Je hebt ruim twee keer de lengte van de Grand Canyon afgelegd.",
      "Je hebt 7,8 keer de lengte van de Grand Canyon afgelegd.",
      "Je hebt 1.234 keer de lengte van de Grand Canyon afgelegd."
    ]
  }.each do |locale, sentences|
    it "writes each kind of ratio in #{locale}" do
      expect(ratios.map { sentence(it, locale:) }).to eq(sentences)
    end
  end

  it "says almost and just over around a whole number, in words up to ten" do
    expect(sentence(1.04)).to eq("That is the Grand Canyon from end to end, with a little to spare.")
    expect(sentence(1.9)).to eq("Your year would stretch the length of the Grand Canyon almost twice.")
    expect(sentence(1.99)).to eq("That is the Grand Canyon, end to end and all the way back.")
    expect(sentence(3.0)).to eq("Your year would stretch the length of the Grand Canyon three times.")
    expect(sentence(9.9)).to eq("Your year would stretch the length of the Grand Canyon almost ten times.")
    expect(sentence(11.0)).to eq("Your year would stretch the length of the Grand Canyon 11 times.")
    expect(sentence(11.4)).to eq("Your year would stretch the length of the Grand Canyon 11 times.")
    expect(sentence(1.16)).to eq("Your year would stretch the length of the Grand Canyon 1.2 times.")
  end

  it "never says zero percent or a hundred percent" do
    expect(sentence(0.0001)).to start_with("That is 1% of")
    expect(sentence(0.849)).to start_with("That is 85% of")
    expect(sentence(0.86)).to eq("That is the Grand Canyon, from one end to very nearly the other.")
  end

  it "says as the crow flies about every journey" do
    wording = { fr: "À vol d’oiseau", en: "As the crow flies", de: "Luftlinie", es: "En línea recta", nl: "Hemelsbreed" }
    journeys = Allure::Stats::ReferenceComparisons::DISTANCES.select { it.kind == :journey }

    wording.each do |locale, words|
      journeys.product([ 0.3, 0.97, 1.0, 1.04, 2.0, 2.4 ]).each do |reference, ratio|
        expect(sentence(ratio, key: reference.key, locale:)).to start_with(words)
      end
    end
  end

  it "writes a whole sentence, without any unit, for every reference in every locale" do
    references = Allure::Stats::ReferenceComparisons::DISTANCES + Allure::Stats::ReferenceComparisons::ELEVATIONS

    User::LOCALES.product(references, ratios + [ 1.04, 1.9, 12.0 ]).each do |locale, reference, ratio|
      text = sentence(ratio, key: reference.key, locale: locale.to_sym)

      expect(text).to match(/\A\p{Lu}.*\.\z/)
      expect(text).not_to include("%{", "translation", "×")
      expect(text).not_to match(/\d[\s\u00A0\u202F]?(?:km|m|cm|metres|meters)\b/)
    end
  end

  describe "previous-year comparison" do
    before { helper.define_singleton_method(:current_user) { nil } }

    def compared(current, previous, metric: :distance, locale: :en)
      comparison = Stats::YearReview::Comparison.new(**Allure::Stats::Trends.compare(current:, previous:))
      I18n.with_locale(locale) { helper.year_review_comparison_sentence(comparison, metric:) }
    end

    it "keeps the percentage up to a doubling" do
      expect(compared(150_000, 100_000)).to eq("Up 50% from 100.0 km in the previous comparable period.")
      expect(compared(200_000, 100_000)).to start_with("Up 100% from")
      expect(compared(40_000, 100_000)).to start_with("Down 60% from")
    end

    it "counts times once the figure has more than doubled" do
      expect(compared(263_010, 21_290)).to eq("12 times the 21.29 km of the previous comparable period.")
      expect(compared(250_000, 100_000)).to eq("2.5 times the 100.0 km of the previous comparable period.")
      expect(compared(250_000, 100_000, locale: :fr))
        .to eq("2,5 fois plus que les 100,0 km de la période comparable précédente.")
    end

    it "gives the previous figure alone when it is next to nothing" do
      expect(compared(2_008, 94, metric: :ascent)).to eq("In the previous comparable period: 94 m.")
      expect(compared(500, 9_000)).to eq("In the previous comparable period: 9.0 km.")
      expect(compared(2_008, 100, metric: :ascent)).to start_with("20 times")
    end

    it "says nothing without a previous figure" do
      expect(compared(1_000, 0)).to be_nil
    end

    it "writes both wordings in every locale" do
      User::LOCALES.each do |locale|
        texts = [ compared(263_010, 21_290, locale: locale.to_sym), compared(2_008, 94, metric: :ascent, locale: locale.to_sym) ]

        expect(texts).to all(match(/\d.*\.\z/))
        expect(texts.join).not_to include("%", "translation")
      end
    end
  end

  describe "#year_review_date" do
    it "writes the first of a month as French does, and only French" do
      expect(I18n.with_locale(:fr) { helper.year_review_date(Date.new(2026, 1, 1)) }).to eq("1er janvier 2026")
      expect(I18n.with_locale(:fr) { helper.year_review_date(Date.new(2026, 3, 11)) }).to start_with("11 mars")
      expect(I18n.with_locale(:en) { helper.year_review_date(Date.new(2026, 1, 1)) }).not_to include("1er")
    end
  end
end
