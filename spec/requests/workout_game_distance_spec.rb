# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Workout game distance" do
  HIDDEN_UNIT_KEYS = %w[
    units.speed.kmh units.speed.mph units.pace.per_km units.pace.per_mi
    units.pace.per_500m units.per_hour
  ].freeze

  def hidden_unit_labels
    HIDDEN_UNIT_KEYS.map { |key| I18n.t(key) }
  end

  def formatted_power(watts)
    number = ActionController::Base.helpers.number_with_delimiter(watts.round, delimiter: I18n.t("number.format.delimiter"))
    "#{number} #{I18n.t("units.power.watt")}"
  end

  def expect_no_hidden_units(text)
    hidden_unit_labels.each do |label|
      expect(text).not_to include(label), "expected the page not to print #{label.inspect}"
    end
  end

  def anomaly_data
    {
      "findings" => [
        { "kind" => "gps_jump", "tier" => "major", "start_distance" => 100.0, "end_distance" => 180.0,
          "start_time" => 20, "end_time" => 21,
          "detail" => { "value" => 288.0, "speed" => 288.0, "metres" => 80, "excess" => 78 },
          "coordinates" => [ [ 6.4075, 45.0711 ] ], "path" => [ [ 6.4074, 45.071 ], [ 6.4075, 45.0711 ] ] },
        { "kind" => "speed_implausible", "start_distance" => 200.0, "end_distance" => 260.0,
          "start_time" => 30, "end_time" => 31, "detail" => { "value" => 140.0, "speed" => 140.0, "ceiling" => 120 } },
        { "kind" => "timestamp_skew", "start_distance" => 300.0, "end_distance" => 360.0,
          "start_time" => 40, "end_time" => 42,
          "detail" => { "value" => 83.1, "speed" => 83.1, "corrected" => 41.6, "count" => 2 } },
        { "kind" => "elevation_step", "start_distance" => 400.0, "end_distance" => 401.0,
          "start_time" => 50, "end_time" => 51, "detail" => { "value" => -60.0, "metres" => -60.0, "seconds" => 1 } },
        { "kind" => "elevation_mismatch", "tier" => "major", "start_distance" => 1_000.0, "end_distance" => 1_100.0,
          "start_time" => 180, "end_time" => 198,
          "detail" => { "value" => 18.7, "metres" => 18.7, "peak" => 25.7, "spread" => 8.1,
                        "first_distance" => 900.0, "first_time" => 170, "count" => 12 } },
        { "kind" => "hr_jump", "start_distance" => 1_200.0, "end_distance" => 1_250.0,
          "start_time" => 220, "end_time" => 221, "detail" => { "value" => 39, "from" => 155, "to" => 116, "seconds" => 1 } }
      ],
      "counts" => {
        "gps_jump" => 1, "speed_implausible" => 1, "timestamp_skew" => 1,
        "elevation_step" => 1, "elevation_mismatch" => 1, "hr_jump" => 1
      },
      "impact" => {
        "max_speed" => { "recorded" => 20.0, "plausible" => 3.0, "basis" => "track",
                         "start_distance" => 90.0, "end_distance" => 190.0 },
        "ascent" => { "recorded" => 80, "gap" => 25.7, "start_distance" => 1_000.0, "end_distance" => 1_100.0 }
      }
    }
  end

  def full_recording(user:, slug:, game_distance:)
    sport = catalog_sport(slug)
    workout = create(:workout, user:, sport:, game_distance:,
                              distance: 3_200.0, duration: 600, moving_time: 580, pause_time: 20,
                              ascent: 80.0, descent: 20.0, min_elevation: 100.0, max_elevation: 180.0,
                              average_speed: 5.333, max_speed: 8.0, average_pace: 188, best_pace: 150,
                              grade_adjusted_pace: 170, average_power: 220, max_power: 300,
                              average_heart_rate: 140, max_heart_rate: 160, data_anomalies: anomaly_data)
    points = [
      { "t" => 0, "d" => 0.0, "lon" => 6.4074, "lat" => 45.0710, "ele" => 100.0, "v" => 5.5, "hr" => 130, "pw" => 200 },
      { "t" => 180, "d" => 1_000.0, "lon" => 6.4074, "lat" => 45.0820, "ele" => 120.0, "v" => 6.0, "hr" => 140, "pw" => 220 },
      { "t" => 360, "d" => 2_000.0, "lon" => 6.4074, "lat" => 45.0930, "ele" => 110.0, "v" => 5.0, "hr" => 150, "pw" => 210 },
      { "t" => 600, "d" => 3_200.0, "lon" => 6.4074, "lat" => 45.1040, "ele" => 180.0, "v" => 6.5, "hr" => 160, "pw" => 240 }
    ]
    create(:track_segment, workout:, distance: 3_200.0, ascent: 80.0, descent: 20.0,
                           min_elevation: 100.0, max_elevation: 180.0, points:)

    create(:detected_lap, :loop, workout:, number: 1, start_distance: 0.0, end_distance: 1_000.0,
                                 distance: 1_000.0, elapsed_time: 180, moving_time: 180,
                                 average_speed: 5.5, average_pace: 182, average_power: 200,
                                 ascent: 20.0, descent: 5.0, average_heart_rate: 135)
    create(:detected_lap, :stop, workout:, number: 2, start_distance: 1_000.0, end_distance: 1_000.0,
                                 distance: 0.0, elapsed_time: 60, moving_time: 0,
                                 average_speed: 0.0, average_pace: nil, average_power: nil)
    create(:detected_lap, :speed_interval, workout:, number: 3, start_distance: 1_000.0, end_distance: 3_000.0,
                                           distance: 2_000.0, elapsed_time: 300, moving_time: 295,
                                           average_speed: 6.666, average_pace: 150, average_power: nil,
                                           ascent: 10.0, descent: 2.0)
    create(:detected_lap, :power_interval, workout:, number: 4, start_distance: 0.0, end_distance: 600.0,
                                           distance: 600.0, elapsed_time: 120, moving_time: 120,
                                           average_speed: 5.0, average_pace: 200, average_power: 280,
                                           ascent: 5.0, descent: 1.0)
    create(:detected_lap, :climb, workout:, number: 5, start_distance: 2_000.0, end_distance: 3_200.0,
                                  distance: 1_200.0, elapsed_time: 600, moving_time: 590,
                                  average_speed: 2.0, average_pace: 500, average_power: 180)
    create(:detected_lap, :descent, workout:, number: 6, start_distance: 1_000.0, end_distance: 2_400.0,
                                    distance: 1_400.0, elapsed_time: 500, moving_time: 490,
                                    average_speed: 2.8, average_pace: 357, average_power: 170)
    1.upto(2) do |number|
      create(:lap, workout:, number:, distance: 3_200.0, elapsed_time: 600, moving_time: 580,
                   average_speed: 5.333, average_pace: 188, average_power: 220,
                   ascent: 80.0, descent: 20.0)
    end

    segment = create(:segment, user:, sport:, distance: 1_000.0)
    create(:segment_effort, workout:, segment:, user:, sport:, distance: 1_000.0,
                            elapsed_time: 180, moving_time: 180, average_speed: 5.555, average_pace: 180,
                            average_power: 230, ascent: 30.0, descent: 5.0,
                            start_point_index: 0, end_point_index: 2)
    workout
  end

  %w[rowing_virtual cycling_virtual].each do |slug|
    %w[metric imperial].each do |unit_system|
      it "hides game figures on a marked #{slug} recording and keeps them unmarked (#{unit_system})" do
        user = create(:user, unit_system:)
        marked = full_recording(user:, slug:, game_distance: true)
        unmarked = full_recording(user:, slug:, game_distance: false)
        sign_in_as(user)

        get workout_path(marked)

        expect(response).to have_http_status(:ok)
        page = response.parsed_body
        text = page.at_css(".page-body").text
        expect_no_hidden_units(text)
        expect(page.text).to include(I18n.t("workouts.game_distance.badge"))
        { "detected" => 200, "intervals" => 280, "recorded" => 220, "segments" => 230 }.each do |key, watts|
          pane = page.at_css("#workout-laps-#{key}")
          expect(pane).to be_present
          expected_power = formatted_power(watts)
          expect(pane.at_css("table").text).to include(expected_power)
          expect(pane.at_css(".allure-analysis-list").text).to include(expected_power)
        end
        distance_unit = unit_system == "metric" ? I18n.t("units.symbols.kilometre") : I18n.t("units.symbols.mile")
        expect(text).to include(distance_unit)

        headers = page.css("th").map { |node| node.text.strip }
        expect(headers & [ I18n.t("workouts.show.laps.gain"), I18n.t("workouts.show.laps.loss") ]).to be_empty
        expect(page.at_css("#workout-laps-splits, #workout-laps-climbs, #workout-laps-descents")).to be_nil

        intervals = page.at_css("#workout-laps-intervals")
        expect(intervals).to be_present
        expect(intervals.text).to include(I18n.t("workouts.show.laps.sources.power_interval"))
        expect(intervals.text).not_to include(I18n.t("workouts.show.laps.sources.speed_interval"))

        expect(page.at_css("#workout-chart-secondary")).to be_present
        chart_options = page.css("#workout-chart-secondary option").map { |option| option["value"] }
        expect(chart_options & %w[speed pace elevation]).to be_empty
        map_options = page.css('[data-map-target="metric"] option').map { |option| option["value"] }
        expect(map_options & %w[speed elevation]).to be_empty

        get workout_path(unmarked)

        control_text = response.parsed_body.at_css(".page-body").text
        expect(hidden_unit_labels.any? { |label| control_text.include?(label) }).to be(true),
               "the unmarked control must still print a speed, pace or elevation rate"
      end
    end
  end

  it "omits speed and elevation from the owner's chart and track JSON but keeps power" do
    user = create(:user)
    workout = create(:workout, user:, sport: catalog_sport("cycling_virtual"), game_distance: true)
    create(:track_segment, workout:, points: [
      { "t" => 0, "d" => 0.0, "lon" => 6.4074, "lat" => 45.071, "ele" => 100.0, "v" => 5.0, "hr" => 130, "pw" => 200 },
      { "t" => 60, "d" => 250.0, "lon" => 6.4092, "lat" => 45.0728, "ele" => 112.0, "v" => 6.0, "hr" => 140, "pw" => 220 }
    ])
    sign_in_as(user)

    get workout_chart_path(workout, version: 2)

    chart = response.parsed_body
    expect(chart["available_series"] & %w[speed elevation]).to be_empty
    expect(chart["available_series"]).to include("power")
    chart["points"].each do |point|
      expect(point).not_to have_key("speed")
      expect(point).not_to have_key("elevation")
      expect(point).to have_key("power")
    end

    get workout_track_path(workout)

    properties = JSON.parse(response.body).fetch("features").map { |feature| feature.fetch("properties") }
    properties.each do |property|
      expect(property).not_to have_key("speed")
      expect(property).not_to have_key("elevation")
      expect(property["power"]).to be_present
    end
  end

  it "omits the effort column and its phone separator from marked recorded laps without power" do
    user = create(:user)
    workout = create(:workout, user:, sport: catalog_sport("cycling_virtual"), game_distance: true)
    create(:track_segment, workout:)
    1.upto(2) do |number|
      create(:lap, :sparse, workout:, number:, distance: 3_200.0, elapsed_time: 600, moving_time: 580,
                            average_speed: 5.5)
    end
    sign_in_as(user)

    get workout_path(workout)

    pane = response.parsed_body.at_css("#workout-laps-recorded")
    expect(pane).to be_present
    headers = pane.css("th").map { |node| node.text.strip }
    expect(headers & [ I18n.t("workouts.show.laps.power"), I18n.t("workouts.show.laps.pace"), I18n.t("workouts.show.laps.speed") ]).to be_empty
    expect(pane.at_css(".allure-analysis-list").text).not_to include("·")
  end

  it "shows the chart unavailable card when only hidden speed and elevation were recorded" do
    user = create(:user)
    workout = create(:workout, user:, sport: catalog_sport("cycling_virtual"), game_distance: true,
                              average_power: nil, max_power: nil, average_heart_rate: nil, max_heart_rate: nil)
    create(:track_segment, workout:, points: [
      { "t" => 0, "d" => 0.0, "lon" => 6.4074, "lat" => 45.071, "ele" => 100.0, "v" => 5.0 },
      { "t" => 60, "d" => 250.0, "lon" => 6.4092, "lat" => 45.0728, "ele" => 112.0, "v" => 6.0 }
    ])
    sign_in_as(user)

    get workout_path(workout)

    expect(response.parsed_body.at_css(".page-body").text).to include(I18n.t("workouts.show.chart.unavailable"))
  end

  it "prints no game figures on a marked credit row with a segment effort" do
    owner = create(:user)
    participant = create(:user)
    source = create(:workout, user: owner, sport: catalog_sport("cycling_virtual"), game_distance: true)
    credit = create(:workout, :credit, user: participant, sport: source.sport, credited_from: source,
                                      game_distance: true, average_speed: 5.5, average_pace: 180)
    segment = create(:segment, user: participant, sport: source.sport)
    create(:segment_effort, workout: credit, segment:, user: participant, sport: source.sport,
                            average_speed: 5.5, average_pace: 180, average_power: 220,
                            ascent: 30.0, descent: 5.0)
    sign_in_as(participant)

    get workout_path(credit)

    expect(response).to have_http_status(:ok)
    page = response.parsed_body
    text = page.at_css(".page-body").text
    expect_no_hidden_units(text)
    pane = page.at_css("#workout-laps-segments")
    expect(pane).to be_present
    expected_power = formatted_power(220)
    expect(pane.at_css("table").text).to include(expected_power)
    expect(pane.at_css(".allure-analysis-list").text).to include(expected_power)
  end
end
