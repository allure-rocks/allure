# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Insights::YearFacts do
  let(:v) { described_class }
  let(:year) { 2025 }
  let(:sports) do
    { "cycling_road" => false, "cycling" => false, "running" => true, "hiking" => true, "kayaking" => false }
      .to_h { |slug, pace| [ slug, v::Sport.new(slug:, pace:, basis: 1_000, virtual: false) ] }
  end

  def day(month, number, in_year = year) = Date.new(in_year, month, number)

  def activity(date, sport: "running", km: 10.0, minutes: 60, ascent: 0, hr: nil, places: [], origin: "import",
               trusted: true)
    @id = @id.to_i + 1
    v::Activity.new(id: @id, date:, sport:, distance: km * 1_000.0, ascent: ascent.to_f,
                    moving_time: (minutes * 60).round, heart_rate: hr, origin:, trusted:,
                    places: places.map { |name, kind| v::Place.new(name:, kind: kind || "town") })
  end

  # +count+ activities, +step+ days apart.
  def series(count, from:, step: 7, **options)
    Array.new(count) { |i| activity(from + (i * step), **options) }
  end

  # An established past: twelve runs spread over the previous year.
  def past(**options) = series(12, from: day(1, 10, year - 1), step: 28, **options)

  def facts(activities, history: [], passes: [], companions: [], range: nil, locale: :fr)
    input = v::Year.new(year:, range: range || (day(1, 1)..day(12, 31)), week_start: "monday", sports:,
                        activities:, history:, segment_passes: passes, companions:)
    described_class.build(input, locale:, unit_system: "metric")
  end

  def ids(...) = facts(...).map(&:id)

  # Copy binds its punctuation and figures with no-break spaces.
  def plain(text) = text&.tr("\u00a0\u202f", "  ")

  def sentence(id, ...) = plain(facts(...).find { it.id == id }&.display)

  it "says nothing about an empty or a thin year" do
    expect(facts([])).to eq([])
    expect(facts(series(6, from: day(3, 1), step: 30, km: 5, minutes: 40))).to eq([])
  end

  describe "a comeback" do
    let(:habit) { series(6, from: day(1, 2), step: 7) }

    it "needs a long pause after a habit and a real return" do
      expect(sentence("break:comeback", habit + series(5, from: day(4, 1))))
        .to eq("Retour le 1er avril après 53 jours sans activité enregistrée : 5 activités ont suivi.")
    end

    it "stays quiet for a short pause, a weak habit or a brief return" do
      expect(ids(habit + series(5, from: day(3, 20)))).not_to include("break:comeback")
      expect(ids(series(3, from: day(1, 2)) + series(5, from: day(4, 1)))).not_to include("break:comeback")
      expect(ids(habit + series(4, from: day(4, 1)))).not_to include("break:comeback")
    end

    it "sees a pause that started the year before" do
      history = series(6, from: day(9, 1, year - 1))

      expect(ids(series(5, from: day(2, 1)), history:)).to include("break:comeback")
    end
  end

  it "tells five days in a row, not four, and no week streak the screen already shows" do
    expect(sentence("streak:days", series(5, from: day(3, 3), step: 1)))
      .to eq("5 jours d’affilée avec une activité, du 3 mars au 7 mars.")
    expect(ids(series(4, from: day(3, 3), step: 1))).not_to include("streak:days")
    expect(ids(series(52, from: day(1, 1))).grep(/streak/)).to eq([])
  end

  describe "a progression at comparable effort" do
    def outings(early_minutes:, late_minutes:, early_hr: 150, late_hr: 150, ascent_late: 0)
      series(6, from: day(1, 5), minutes: early_minutes, hr: early_hr) +
        series(6, from: day(5, 5), minutes: (early_minutes + late_minutes) / 2.0, hr: early_hr) +
        series(6, from: day(10, 5), minutes: late_minutes, hr: late_hr, ascent: ascent_late)
    end

    it "compares the first and last third of the comparable outings" do
      expect(sentence("progression:speed", outings(early_minutes: 60, late_minutes: 54)))
        .to eq("Course à pied : sur des sorties d’environ 10,0 km, votre allure est passée de 6:00 /km " \
               "(janvier–février) à 5:24 /km (octobre–novembre).")
    end

    it "never writes the heart rate it checked" do
      expect(facts(outings(early_minutes: 60, late_minutes: 54), locale: :en).map(&:display).join)
        .not_to match(/heart|bpm|150/)
    end

    it "asks for a bigger gain without heart rate" do
      expect(ids(outings(early_minutes: 60, late_minutes: 54, early_hr: nil, late_hr: nil)))
        .to include("progression:speed")
      expect(ids(outings(early_minutes: 60, late_minutes: 57.5, early_hr: nil, late_hr: nil)))
        .not_to include("progression:speed")
    end

    it "stays quiet when the heart worked harder, the gain is small or the terrain differs" do
      expect(ids(outings(early_minutes: 60, late_minutes: 54, late_hr: 158))).not_to include("progression:speed")
      expect(ids(outings(early_minutes: 60, late_minutes: 59))).not_to include("progression:speed")
      expect(ids(outings(early_minutes: 60, late_minutes: 54, ascent_late: 300))).not_to include("progression:speed")
    end

    it "never reports a slower year" do
      expect(ids(outings(early_minutes: 54, late_minutes: 60))).not_to include("progression:speed")
    end
  end

  describe "milestones" do
    it "tells the highest distance crossed for the first time" do
      expect(sentence("milestone:running", [ activity(day(10, 19), km: 42.4, minutes: 230) ], history: past(km: 15)))
        .to eq("Votre premier marathon enregistré : 42,4 km, le 19 octobre.")
    end

    it "stays quiet when it was done before, without a past, or on an untrusted file" do
      long = activity(day(10, 19), km: 22)

      expect(ids([ long ], history: past(km: 25))).not_to include("milestone:running")
      expect(ids([ long ], history: past.first(4))).not_to include("milestone:running")
      expect(ids([ activity(day(10, 19), km: 22, trusted: false) ], history: past)).not_to include("milestone:running")
    end

    it "tells a first big climb" do
      expect(ids([ activity(day(5, 1), ascent: 1_200) ], history: past(ascent: 300))).to include("milestone:ascent")
      expect(ids([ activity(day(5, 1), ascent: 900) ], history: past(ascent: 300))).not_to include("milestone:ascent")
    end
  end

  describe "a first time in a sport" do
    it "is told only with a real past" do
      rows = [ activity(day(6, 14), sport: "kayaking") ]

      expect(sentence("first:sport:1", rows, history: past))
        .to eq("Une première cette année : Kayak, à partir du 14 juin.")
      expect(ids(rows, history: past.first(8))).not_to include("first:sport:1")
      expect(ids(rows)).not_to include("first:sport:1")
    end

    it "does not call a road ride new after a generic one" do
      expect(ids([ activity(day(6, 14), sport: "cycling_road") ], history: past(sport: "cycling")))
        .not_to include("first:sport:1")
    end
  end

  describe "what one returns to" do
    def passes(rows, times)
      rows.zip(times).map do |row, seconds|
        v::SegmentPass.new(segment_id: 1, name: "La Côte", sport: row.sport, workout_id: row.id,
                           started_at: row.date.to_time, elapsed_time: seconds)
      end
    end

    it "counts a segment from five workouts and its gain from three" do
      rows = series(5, from: day(2, 1))
      options = { passes: passes(rows, [ 400, 390, 395, 380, 360 ]) }

      expect(ids(rows, **options)).to include("return:segment", "return:segment_gain")
      expect(sentence("return:segment_gain", rows, **options))
        .to eq("« La Côte » : 6:00 à votre meilleur passage, 40 s de mieux qu’au premier de l’année.")
    end

    it "stays quiet below the passes or when the first go stays the best" do
      rows = series(4, from: day(2, 1))

      expect(ids(rows, passes: passes(rows, [ 300, 320, 330, 340 ])))
        .not_to include("return:segment", "return:segment_gain")
    end

    it "keeps an untrusted pass out of the gain" do
      rows = series(2, from: day(2, 1)) + [ activity(day(3, 1), trusted: false) ]

      expect(ids(rows, passes: passes(rows, [ 400, 399, 200 ]))).not_to include("return:segment_gain")
    end

    it "keeps a pass without a time out of the gain but still counts it as a return" do
      rows = series(5, from: day(2, 1))
      options = { passes: passes(rows, [ 400, 390, nil, 395, 360 ]) }
      found = facts(rows, **options)

      expect(found.map(&:id)).to include("return:segment", "return:segment_gain")
      expect(sentence("return:segment_gain", rows, **options))
        .to eq("« La Côte » : 6:00 à votre meilleur passage, 40 s de mieux qu’au premier de l’année.")
    end

    it "tells a summit returned to three times, never a town" do
      summit = [ [ "Namur" ], [ "Le Signal", "summit" ] ]

      expect(sentence("return:place", series(3, from: day(2, 1), places: summit)))
        .to eq("Le Signal (sommet) : 3 de vos activités sont passées par là.")
      expect(ids(series(8, from: day(2, 1), places: [ [ "Namur" ] ]))).not_to include("return:place")
    end
  end

  it "tells the most faithful companion from three shared workouts" do
    rows = series(5, from: day(2, 1))
    paul = rows.first(3).map { v::Companion.new(workout_id: it.id, person: 7, name: "Paul") }
    lea = rows.last(2).map { v::Companion.new(workout_id: it.id, person: 8, name: "Léa") }

    found = facts(rows, companions: paul + lea).find { it.id == "company:top" }

    expect(found).to have_attributes(value: 3)
    expect(plain(found.display)).to eq("3 activités partagées avec Paul cette année.")
    expect(ids(rows, companions: paul.first(2) + lea)).not_to include("company:top")
  end

  describe "the longest month in distance" do
    # August leads in moving time, which the months screen names; May in distance.
    let(:rows) do
      series(20, from: day(1, 2), step: 3, km: 5) + series(3, from: day(5, 3), km: 60) +
        series(4, from: day(8, 3), km: 10, minutes: 300)
    end

    it "is told only when it is not the month the screen already names" do
      expect(sentence("month:distance", rows)).to eq("C’est en mai que vous avez couvert le plus de distance : 180 km.")
      expect(ids(rows + series(4, from: day(5, 4), minutes: 600))).not_to include("month:distance")
    end
  end

  it "tells a sport taking over another at mid-year" do
    rides = series(10, from: day(1, 4), sport: "cycling_road")
    runs = series(10, from: day(8, 1))

    expect(ids(rides + runs)).to include("takeover:sport")
    expect(ids(rides + runs.first(7))).not_to include("takeover:sport")
    expect(ids(rides + runs + series(10, from: day(1, 5), minutes: 40))).not_to include("takeover:sport")
  end

  describe "unusual days and weeks" do
    let(:routine) { series(25, from: day(1, 4), minutes: 60, km: 10) }

    it "tells a day three times the usual one and at least three hours" do
      found = facts(routine + [ activity(day(8, 2), minutes: 240, km: 30) ]).find { it.id == "peak:day" }

      expect(plain(found.display))
        .to eq("Le 2 août, 4 h d’activité, soit 4,0 fois une de vos journées actives habituelles.")
      expect(found.workout_ids.size).to eq(1)
      expect(ids(routine + [ activity(day(8, 2), minutes: 170) ])).not_to include("peak:day")
    end

    it "tells a week far beyond the usual one" do
      expect(ids(routine + [ activity(day(8, 2), km: 60) ])).to include("peak:week")
      expect(ids(routine + [ activity(day(8, 2), km: 12) ])).not_to include("peak:week")
    end

    it "tells a day with three sports" do
      rows = %w[running kayaking cycling].map { activity(day(8, 2), sport: it) }

      expect(ids(rows)).to include("peak:sports")
      expect(ids(rows.first(2))).not_to include("peak:sports")
    end
  end

  describe "one outing's share" do
    let(:routine) { series(10, from: day(1, 4), ascent: 100, km: 10) }

    it "tells it from fifteen percent of a busy year, once per outing" do
      found = facts(routine + [ activity(day(8, 2), ascent: 400, km: 30) ]).select { it.kind == "proportion" }

      expect(found.map(&:id)).to eq([ "proportion:ascent" ])
      expect(plain(found.first.display))
        .to eq("Une seule sortie, le 2 août (Course à pied), a fait 29 % du dénivelé de l’année : 400 m.")
    end

    it "asks a small year for a dominant outing" do
      small = series(5, from: day(1, 4), ascent: 275)

      expect(ids(small + [ activity(day(8, 2), ascent: 1_793) ])).to include("proportion:ascent")
      expect(ids(small + [ activity(day(8, 2), ascent: 600) ]).grep(/proportion/)).to eq([])
      expect(ids(series(4, from: day(1, 4), ascent: 100) + [ activity(day(8, 2), ascent: 900) ]))
        .to include("proportion:ascent")
      expect(ids(series(3, from: day(1, 4), ascent: 100) + [ activity(day(8, 2), ascent: 900) ]).grep(/proportion/))
        .to eq([])
    end

    it "stays quiet for an ordinary outing or a year with little ascent" do
      expect(ids(routine + [ activity(day(8, 2), ascent: 100) ]).grep(/proportion/)).to eq([])
      expect(ids(series(5, from: day(1, 4), ascent: 20) + [ activity(day(8, 2), ascent: 600) ]).grep(/proportion/))
        .to eq([])
    end
  end

  describe "against the year before" do
    let(:before) { series(12, from: day(1, 4, year - 1), step: 30) }

    it "tells more active days, never the distance or ascent its screens already compare" do
      found = facts(series(20, from: day(1, 4), step: 15, km: 30, ascent: 500), history: before)

      expect(found.map(&:id).grep(/shift/)).to eq([ "shift:days" ])
      expect(plain(found.find { it.id == "shift:days" }.display))
        .to eq("67 % de jours actifs en plus qu’en 2024 : 20 contre 12.")
    end

    it "never tells a smaller year or compares with a partly imported one" do
      expect(ids(series(6, from: day(1, 4), step: 60), history: before).grep(/shift/)).to eq([])
      cramped = series(12, from: day(11, 1, year - 1), step: 3, km: 1)
      expect(ids(series(20, from: day(1, 4), step: 15), history: cramped).grep(/shift/)).to eq([])
    end

    it "compares a live year with the same span" do
      late = series(12, from: day(9, 1, year - 1), step: 7)
      found = ids(series(20, from: day(1, 4), step: 8), history: late, range: day(1, 1)..day(6, 30))

      expect(found.grep(/shift/)).to eq([])
    end
  end

  it "words every fact in every language, each id once" do
    rows = series(30, from: day(1, 4), step: 1, ascent: 100) + [ activity(day(8, 2), km: 120, ascent: 2_500) ]

    %i[fr en de es nl].each do |locale|
      found = facts(rows, history: past, locale:)
      expect(found.size).to be >= 3
      expect(found).to all(be_a(Allure::Insights::YearFact))
      expect(found.map(&:id)).to eq(found.map(&:id).uniq)
      expect(found.map(&:display).join(" ")).not_to match(/%\{|translation missing/i)
    end
  end
end
