# frozen_string_literal: true

require "rails_helper"

RSpec.describe "List tidying" do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  it "omits unmeasured distance from stacked workout rows and dashes it in the table" do
    workout = create(:workout, :unpositioned, user:, title: "Zero distance", distance: 0)

    get workouts_path(view: "table")
    page = response.parsed_body

    stacked = page.css("ul.allure-workout-list li").find { |row| row.text.include?(workout.title) }
    expect(stacked.text).not_to include("0 m", "—")
    expect(stacked.text).to include("1:00")

    table_row = page.css("div.allure-table-card table tbody tr").find { |row| row.text.include?(workout.title) }
    expect(table_row.text).to include("—")
  end

  it "does not print zero distance on workout cards or the feed" do
    workout = create(:workout, user:, title: "Zero distance", distance: 0)
    create(:track_segment, workout:)
    publish_workout!(user:, workout:, profile: create(:publishing_profile, :without_endpoint_masks, user:))

    get workouts_path
    card = response.parsed_body.css("div.card").find { |node| node.text.include?(workout.title) }
    expect(card.text).not_to include("0 m")

    get feed_path
    item = response.parsed_body.css("article.feed-item").find { |node| node.text.include?(workout.title) }
    expect(item.text).not_to include("0 m")
  end

  it "uses a dash for zero equipment totals and zero distance records" do
    equipment = create(:equipment, user:, total_distance: 0, total_workouts: 1)
    workout = create(:workout, user:, distance: 0)
    record = Record.find_or_initialize_by(user:, sport: workout.sport, record_type: "FD")
    record.assign_attributes(value: 0, workout:, workout_started_at: workout.started_at)
    record.save!

    get equipments_path
    card = response.parsed_body.css(".card").find { |node| node.text.include?(equipment.label) }
    expect(card.text).to include("—")
    expect(card.text).not_to include("0 m")

    get equipment_path(equipment)
    expect(response.parsed_body.text).not_to include("0 m")

    get records_path
    row = response.parsed_body.css("tbody tr").find { |node| node.text.include?(I18n.t("records.types.fd")) }
    expect(row.text).to include("—")
    expect(row.text).not_to include("0 m")
  end

  it "uses the plain course name only in the stacked segment list" do
    virtual = catalog_sport("cycling_virtual")
    segment = create(:segment, user:, sport: nil, name: "Fuego Flats", distance: 495, visibility: "public")
    workout = create(:workout, user:, sport: virtual)
    create(:workout_publication, workout:, publishing_profile: public_publishing_profile_for(user), status: "active")
    create(:segment_effort, segment:, workout:, user:, sport: virtual, elapsed_time: 120, moving_time: 115)

    get segments_path(tab: "mine")
    page = response.parsed_body
    stacked_link = page.at_css("ul.allure-segment-list a.stretched-link")

    expect(stacked_link.text).to eq("Fuego Flats")
    expect(stacked_link["aria-label"]).to include("Fuego Flats (Vélo virtuel)")
    expect(stacked_link.ancestors("li").first.text).to include("Vélo virtuel", "495 m")

    wide_link = page.at_css("table.allure-segment-table a.stretched-link")
    expect(wide_link.text).to include("Fuego Flats (Vélo virtuel)")
  end

  it "keeps publishing-profile actions side by side" do
    profile = create(:publishing_profile, :custom, user:, name: "A very long profile name for a narrow phone")

    get publishing_profiles_path
    row = response.parsed_body.css("table tbody tr").find { |node| node.text.include?(profile.name) }
    actions = row.at_css("td:last-child > div")
    expect(actions["class"]).to include("flex-row")
    expect(actions["class"]).not_to include("flex-column")
  end

  it "names the heart-rate preview table by its card title" do
    get settings_heart_rate_path
    table = response.parsed_body.at_css("table.allure-zones-table")
    expect(table.at_css("caption")).to be_nil
    expect(response.parsed_body.at_css("##{table['aria-labelledby']}").text)
      .to eq(I18n.t("settings.heart_rate.zones_title"))
  end
end
