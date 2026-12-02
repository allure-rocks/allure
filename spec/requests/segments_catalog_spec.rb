# frozen_string_literal: true

require "rails_helper"

# The members' side of the catalogs (docs/dev/CATALOGS.md §9).
RSpec.describe "Catalog courses" do
  let(:member) { create(:user) }
  let(:sport) { create(:sport) }
  let(:catalog) { create(:course_catalog, name: "Cols du club", attribution: "Club data") }

  it "shows a catalog course with its catalog and no member actions" do
    course = create(:catalog_course, catalog:, name: "Col du catalogue")
    sign_in_as(member)

    get segment_path(course)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Col du catalogue", "Cols du club", "Club data")
    expect(response.body).not_to include(edit_segment_path(course))
  end

  it "answers 404 for a disabled catalog's course" do
    course = create(:catalog_course, catalog: create(:course_catalog, active: false))
    sign_in_as(member)

    get segment_path(course)

    expect(response).to have_http_status(:not_found)
  end

  it "never lets a member edit or delete a catalog course" do
    course = create(:catalog_course, catalog:)
    sign_in_as(member)

    patch segment_path(course), params: { segment: { name: "Mine" } }
    expect(response).to have_http_status(:not_found)

    delete segment_path(course)
    expect(response).to have_http_status(:not_found)
    expect(course.reload.name).not_to eq("Mine")
  end

  it "narrowest origin filter: Mes parcours keeps created courses and drops untraversed catalog ones" do
    create(:catalog_course, catalog:, name: "Col du catalogue")
    create(:segment, user: member, name: "Mon col")
    sign_in_as(member)

    get segments_path(tab: "mine", origin: Segments::ListQuery::CREATED_FILTER)
    expect(response.body).to include("Mon col")
    expect(response.body).not_to include("Col du catalogue")

    get segments_path(tab: "mine", origin: catalog.key)
    expect(response.body).not_to include("Col du catalogue", "Mon col")
  end

  it "lists a traversed catalog route on Mes parcours with a record column" do
    course = create(:catalog_course, :route, catalog:, name: "Tour du lac", sport:)
    workout = create(:workout, user: member, sport:)
    create(:workout_publication, workout:, publishing_profile: public_publishing_profile_for(member), status: "active")
    create(:segment_effort, segment: course, workout:, user: member, sport:,
                            elapsed_time: 900, moving_time: 890)
    sign_in_as(member)

    get segments_path(tab: "mine")

    expect(response.body).to include("Tour du lac", I18n.t("segments.index.table.record"))
  end

  it "shows the catalog board on the leaderboard page" do
    course = create(:catalog_course, catalog:)
    sign_in_as(member)

    get segment_leaderboard_path(course)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Cols du club")
  end
end
