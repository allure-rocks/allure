# frozen_string_literal: true

require "rails_helper"

RSpec.describe Stats::YearReviewCard do
  let(:user) { create(:user, display_name: "Ada Card", time_zone: "Europe/Paris") }
  let(:running) { catalog_sport("running") }
  let(:cycling) { catalog_sport("cycling") }
  let(:hiking) { catalog_sport("hiking") }
  let(:walking) { catalog_sport("walking") }
  let(:today) { Date.new(2027, 1, 15) }

  def workout(sport: running, started_at: Time.utc(2026, 5, 1, 10), distance: 10_000.0, moving_time: 3_600,
    ascent: 100.0, **attributes)
    create(:workout, user:, sport:, started_at:, distance:, moving_time:, ascent:, duration: moving_time + 60,
      pause_time: 60, average_speed: moving_time.positive? ? distance / moving_time : 0.0, **attributes)
  end

  def review(year: 2026, today: self.today)
    Stats::YearReview.new(user:, year:, today:).call
  end

  def card(review: self.review, **options)
    described_class.new(review:, user:, view: ApplicationController.helpers, **options).content
  end

  # Every string the renderer is given, nested figures and sports included.
  def texts(value)
    case value
    when Data then texts(value.to_h)
    when Hash then value.values.flat_map { texts(it) }
    when Array then value.flat_map { texts(it) }
    when String then [ value ]
    else []
    end
  end

  def figures(content) = content.figures.map { [ it.label, it.value ] }

  it "leads with the distance, then workouts, ascent and moving time" do
    workout
    workout(sport: cycling, started_at: Time.utc(2026, 7, 1, 10), distance: 30_000, moving_time: 7_200, ascent: 400)

    content = I18n.with_locale(:en) { card }

    expect(content).to have_attributes(year: "2026", headline: "My year in motion", subtitle: nil,
      account_name: "Ada Card", brand_line: "Made with Allure",
      notice: "Activities never published are counted.")
    expect(figures(content)).to eq([
      [ "distance", "40.0 km" ], [ "workouts", "2" ], [ "elevation gain", "500 m" ], [ "moving time", "3h" ]
    ])
    expect(content.sports.map { [ it.label, it.share_label ] }).to eq([ [ "Cycling", "67%" ], [ "Running", "33%" ] ])
    expect(content.sports.map(&:share)).to all(be_between(0, 1))
    expect(content.months).to eq([ 0, 0, 0, 0, 0.5, 0, 1.0, 0, 0, 0, 0, 0 ])
    expect(content.comparison).to be_nil
  end

  it "carries no fact sentence onto the shared image" do
    create_notable_year(user, year: 2026)
    fact = Stats::YearHighlights.new(user:, year: 2026, today:).call.fetch("elevation")

    expect(texts(card).join(" ")).not_to include(fact.display)
  end

  it "keeps three sports" do
    workout(moving_time: 4_000)
    workout(sport: cycling, moving_time: 3_000)
    workout(sport: hiking, moving_time: 2_000)
    workout(sport: walking, moving_time: 1_000)

    expect(card.sports.map(&:label)).to eq([ running, cycling, hiking ].map(&:translated_name))
  end

  it "uses the distance screen's sentence against the year before" do
    workout(distance: 20_000)
    workout(started_at: Time.utc(2025, 5, 1, 10), distance: 10_000)
    built = review

    expected = I18n.with_locale(:en) do
      ApplicationController.helpers.year_review_comparison_sentence(built.previous_year.comparisons.distance,
        unit_system: "metric")
    end

    expect(I18n.with_locale(:en) { card(review: built).comparison }).to eq(expected)
    expect(expected).to be_present
  end

  it "says a live year is still running, without a date" do
    workout
    live = review(today: Date.new(2026, 6, 30))

    expect(I18n.with_locale(:en) { card(review: live).subtitle }).to eq("The year so far")
  end

  it "leads with the moving time, or the workouts, when there is no distance" do
    workout(distance: 0, ascent: 0)
    expect(I18n.with_locale(:en) { figures(card) }).to eq([ [ "moving time", "1h" ], [ "workout", "1" ] ])
    expect(card.comparison).to be_nil

    Workout.where(user:).update_all("moving_time = 0, pause_time = duration, average_speed = 0")
    content = I18n.with_locale(:en) { card }
    expect(figures(content)).to eq([ [ "workout", "1" ] ])
    expect(content.sports).to be_empty
    expect(content.months[4]).to eq(1.0)
  end

  it "formats in the owner's units" do
    user.update!(unit_system: "imperial")
    workout(distance: 1_609.344, ascent: 304.8)

    expect(I18n.with_locale(:en) { card.figures.map(&:value) }).to include("1.0 mi", "1,000 ft")
  end

  it "leaves the name out when the owner asks" do
    workout
    content = card(account_name: false)

    expect(content.account_name).to be_nil
    expect(texts(content.to_h).join(" ")).not_to include("Ada", user.username)
  end

  it "carries no title, place, person, equipment or date, in any language" do
    other = create(:user, username: "grimaldine", display_name: "Grimaldine Other")
    mine = workout(title: "Quillfeather loop", description: "Note about Thistlewick")
    create(:workout_place_name, workout: mine, name: "Vellumbourg")
    create(:workout_toponymy, workout: mine,
      start_place: { "name" => "Vellumbourg-Gare", "city" => "Vellumbourg" })
    workout(started_at: Time.utc(2025, 5, 1, 10), title: "Quillfeather before")
    create(:workout, user: other, sport: running, started_at: Time.utc(2026, 5, 1, 10), title: "Elsewhere ride")
    built = review

    User::LOCALES.each do |locale|
      I18n.with_locale(locale) do
        said = texts(card(review: built).to_h.except(:account_name)).join(" | ")
        # The check reads the whole card, nested rows included.
        expect(said).to include(running.translated_name)
        names = (I18n.t("date.month_names") + I18n.t("date.day_names")).compact

        expect(said).not_to match(/Quillfeather|Thistlewick|Vellumbourg|Grimaldine|grimaldine|Elsewhere/)
        expect(said).not_to match(/\b(#{names.map { Regexp.escape(it) }.join("|")})\b/i)
        expect(said).not_to match(%r{\b\d{4}-\d\d-\d\d\b|\b\d{1,2}[/-]\d{1,2}\b|\b\d{1,2}\.\d{1,2}\.\d{2,4}\b})
      end
    end
  end

  # The guarantee rather than the sample: the card can only see totals.
  it "reads nothing of the review but its totals, sports and months" do
    workout
    workout(started_at: Time.utc(2025, 5, 1, 10))
    built = review
    previous = Data.define(:comparisons).new(comparisons: Data.define(:distance).new(
      distance: built.previous_year.comparisons.distance
    ))
    month = Data.define(:moving_time, :workouts)
    sport = Data.define(:sport, :moving_time, :moving_time_share)
    totals_only = Data.define(:year, :in_progress, :totals, :previous_year, :months, :sports) do
      def in_progress? = in_progress
    end.new(
      year: built.year, in_progress: built.in_progress, totals: built.totals, previous_year: previous,
      months: built.months.map { month.new(moving_time: it.moving_time, workouts: it.workouts) },
      sports: built.sports.map { sport.new(sport: it.sport, moving_time: it.moving_time, moving_time_share: it.moving_time_share) }
    )

    expect(card(review: totals_only)).to eq(card(review: built))
  end

  it "draws with every format and style" do
    workout
    content = card

    Stats::YearReviewImage::FORMATS.product(Stats::YearReviewImage::STYLES).each do |format, style|
      expect(Stats::YearReviewImage.new(content:, format:, style:).call.byteslice(0, 4).bytes).to eq([ 137, 80, 78, 71 ])
    end
  end
end
