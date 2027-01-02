# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Game distance markers" do
  let(:user) { create(:user) }
  let(:virtual_sport) { catalog_sport("rowing_virtual") }
  let(:badge_label) { I18n.t("workouts.game_distance.badge") }

  def badge_in(node)
    node.css("[aria-label]").find { |element| element["aria-label"] == badge_label }
  end

  def row_with_title(rows, title)
    rows.find { |row| row.text.include?(title) }
  end

  def publish(workout, game_distance:)
    PublishingProfile.ensure_built_ins_for!(workout.user)
    profile = workout.user.publishing_profiles.find_by!(built_in_key: "public")
    create(
      :workout_publication,
      workout:, publishing_profile: profile, game_distance:,
      representation: {
        "title" => workout.title, "sport_slug" => workout.sport.slug,
        "started_at" => workout.started_at.iso8601, "metrics" => {}
      }
    )
  end

  it "marks only the marked workout in the phone activity rows" do
    marked = create(:workout, user:, sport: virtual_sport, title: "Marked game distance", game_distance: true)
    plain = create(:workout, user:, sport: virtual_sport, title: "Plain virtual workout")
    sign_in_as(user)

    get workouts_path(view: "table")

    rows = response.parsed_body.css(".allure-workout-list > li")
    marked_row = row_with_title(rows, marked.title)
    plain_row = row_with_title(rows, plain.title)
    expect(badge_in(marked_row)).to be_present
    expect(badge_in(marked_row)["class"]).to include("allure-badge-icon")
    expect(badge_in(plain_row)).to be_nil
  end

  it "marks a marked publication in the feed and not an unmarked one beside it" do
    viewer = create(:user, username: "viewer")
    author = create(:user, username: "author")
    marked = create(:workout, user: author, sport: virtual_sport, title: "Marked feed", game_distance: true)
    plain = create(:workout, user: author, sport: virtual_sport, title: "Plain feed")
    publish(marked, game_distance: true)
    publish(plain, game_distance: false)
    viewer_actor = Federation::ActorProvisioner.new(user: viewer).call!
    create(:following, :accepted, follower_actor: viewer_actor,
                                 followed_actor: Federation::ActorProvisioner.new(user: author).call!)
    sign_in_as(viewer)

    get feed_path

    cards = response.parsed_body.css("article.feed-item")
    marked_card = row_with_title(cards, marked.title)
    plain_card = row_with_title(cards, plain.title)
    expect(badge_in(marked_card)).to be_present
    expect(badge_in(plain_card)).to be_nil
  end

  it "shows the full badge on a marked credit page and not on an unmarked one" do
    owner = create(:user)
    participant = create(:user)
    marked_source = create(:workout, user: owner, sport: virtual_sport, title: "Marked source", game_distance: true)
    marked_credit = create(:workout, :credit, user: participant, sport: virtual_sport,
                                              credited_from: marked_source, game_distance: true, title: "Marked credit")
    plain_source = create(:workout, user: owner, sport: virtual_sport, title: "Plain source")
    plain_credit = create(:workout, :credit, user: participant, sport: virtual_sport,
                                             credited_from: plain_source, title: "Plain credit")
    sign_in_as(participant)

    get workout_path(marked_credit)
    marked_badges = response.parsed_body.at_css(".allure-page-header__badges")
    expect(marked_badges.text).to include(badge_label)

    get workout_path(plain_credit)
    plain_badges = response.parsed_body.at_css(".allure-page-header__badges")
    expect(plain_badges.text).not_to include(badge_label)
  end

  it "names the game distance and hides ascent in both picker presentations" do
    marked_latest = create(:workout, user:, sport: virtual_sport, title: "Marked latest",
                                     game_distance: true, ascent: 123, started_at: 1.day.ago)
    plain = create(:workout, user:, sport: virtual_sport, title: "Plain older",
                            ascent: 123, started_at: 2.days.ago)
    marked_older = create(:workout, user:, sport: virtual_sport, title: "Marked older",
                                   game_distance: true, ascent: 123, started_at: 3.days.ago)
    sign_in_as(user)

    get new_segment_path

    page = response.parsed_body
    latest = page.at_css("section[aria-labelledby='segment-source-latest']")
    expect(latest.at_css("a.btn-primary")["href"]).to eq(new_workout_segment_path(marked_latest))
    expect(latest.text).to include(badge_label)
    expect(latest.text).not_to include("123 m")

    rows = page.css("ul.allure-source-list > li")
    marked_row = row_with_title(rows, marked_older.title)
    plain_row = row_with_title(rows, plain.title)
    expect(marked_row.text).to include(badge_label)
    expect(marked_row.text).not_to include("123 m")
    expect(plain_row.text).not_to include(badge_label)
    expect(plain_row.text).to include("123 m")
  end
end
