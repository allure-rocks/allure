# frozen_string_literal: true

require "rails_helper"

# One member's starred course (docs/dev/SEGMENTS.md §7.1): one row per member
# and course, the Favoris tab of the index, the star in the rows and on the
# course page, the idempotent toggle, and the records banner of Mes parcours.
RSpec.describe SegmentFavorite do
  let(:viewer) { create(:user) }
  let(:sport) { create(:sport) }
  let(:segment) { create(:segment, user: viewer, sport:, name: "Côte de la Citadelle") }

  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "allure-test-password" }
  end

  it "keeps one row per member and course" do
    create(:segment_favorite, user: viewer, segment:)

    expect { create(:segment_favorite, user: viewer, segment:) }
      .to raise_error(ActiveRecord::RecordInvalid)
  end

  it "goes with its owner and its course" do
    create(:segment_favorite, user: viewer, segment:)

    expect { viewer.destroy! }.to change(described_class, :count).by(-1)
  end

  it "carries a starred course through its catalog's replacement" do
    catalog = create(:course_catalog)
    original = Allure::Courses::Course.new(
      key: "col", name: "Col", coordinates: [ [ 6.4074, 45.0710 ], [ 6.4092, 45.0728 ] ],
      elevations: [ 100, 112 ], kind: "segment"
    )
    Catalogs::Apply.new(catalog:, courses: [ original ]).call
    live = catalog.segments.sole
    create(:segment_favorite, user: viewer, segment: live)
    changed = Allure::Courses::Course.new(
      key: "col", name: "Col", coordinates: [ [ 6.4074, 45.0710 ], [ 6.4099, 45.0735 ] ],
      elevations: [ 100, 112 ], kind: "segment"
    )

    result = Catalogs::Apply.new(catalog:, courses: [ changed ]).call

    expect(result.replaced).to eq(1)
    expect(viewer.segment_favorites.reload.where(segment_id: catalog.segments.where(active: true)).exists?).to be(true)
  end

  describe "the star" do
    before { sign_in(viewer) }

    it "stars and unstars a course, and stays idempotent" do
      post segment_favorite_path(segment)
      expect(viewer.segment_favorites.where(segment:)).to exist

      post segment_favorite_path(segment)
      expect(viewer.segment_favorites.where(segment:).count).to eq(1)

      delete segment_favorite_path(segment)
      expect(viewer.segment_favorites.where(segment:)).not_to exist

      delete segment_favorite_path(segment)
      expect(response).to redirect_to(segments_path)
    end

    it "answers 404 for an unreadable course" do
      hidden = create(:segment, name: "Col privé")

      post segment_favorite_path(hidden)

      expect(response).to have_http_status(:not_found)
      expect(viewer.segment_favorites.where(segment: hidden)).not_to exist
    end

    it "carries the star on the course page header and in the list rows" do
      create(:segment_favorite, user: viewer, segment:)

      get segment_path(segment)
      expect(response.body).to include(I18n.t("segments.favorite.remove"))
      page = Nokogiri::HTML(response.body)
      expect(page.css("button.allure-favorite-button.is-on[aria-pressed='true']").size).to eq(1)
      header = page.at_css(".page-header .allure-page-header")
      expect(header.css(".btn-sm")).to be_empty
      expect(header.at_css(".allure-page-header__actions button.allure-favorite-button")["class"])
        .to include("btn-outline-secondary")
      expect(header.css("button.allure-favorite-button").size).to eq(1)
      expect(header.at_css(".allure-page-header__overflow a.dropdown-item.d-md-none")).to be_present
      expect(header.at_css(".allure-page-header__overflow form[action='#{segment_favorite_path(segment)}']")).to be_nil

      get segments_path(tab: "mine")
      expect(Nokogiri::HTML(response.body).css("form[action='#{segment_favorite_path(segment)}']").size).to eq(2)
      expect(Nokogiri::HTML(response.body).at_css("button.allure-favorite-button.is-on")).to be_present
    end

    it "keeps regular header and mobile-menu variants in the out-of-band answer" do
      post segment_favorite_path(segment), headers: { "X-Requested-With" => "XMLHttpRequest" },
                                           params: { icon_only: false, size: "md", menu_item: false }

      page = Nokogiri::HTML(response.body)
      button = page.at_css("button.allure-favorite-button.is-on")
      expect(button["class"]).to include("btn-outline-secondary")
      expect(button["class"]).not_to include("btn-sm")
      expect(page.at_css("form input[name='size']")["value"]).to eq("md")

      delete segment_favorite_path(segment), headers: { "X-Requested-With" => "XMLHttpRequest" },
                                             params: { icon_only: false, size: "md", menu_item: true }

      page = Nokogiri::HTML(response.body)
      button = page.at_css("button.dropdown-item.d-md-none")
      expect(button).to be_present
      expect(page.at_css("form input[name='menu_item']")["value"]).to eq("true")
    end

    it "answers the out-of-band star with the star's own markup, and only the plain form redirects" do
      post segment_favorite_path(segment), headers: { "X-Requested-With" => "XMLHttpRequest" }, params: { icon_only: true }

      expect(response).to have_http_status(:ok)
      expect(viewer.segment_favorites.where(segment:)).to exist
      expect(flash[:notice]).to be_nil
      page = Nokogiri::HTML(response.body)
      button = page.at_css("button.allure-favorite-button.is-on[aria-pressed='true']")
      expect(button).to be_present
      # The form comes back with the action it needs, so the next click toggles
      # the other way, and with the variant that rendered it.
      expect(page.at_css("form[action='#{segment_favorite_path(segment)}']")).to be_present
      expect(page.at_css("form input[name='icon_only']")["value"]).to eq("true")

      delete segment_favorite_path(segment), headers: { "X-Requested-With" => "XMLHttpRequest" }
      expect(Nokogiri::HTML(response.body).at_css("button.allure-favorite-button.is-on")).to be_nil
    end
  end

  describe "the Favoris tab" do
    before { sign_in(viewer) }

    it "lists the starred courses of every kind, most recently starred first" do
      route = create(:segment, :route, user: viewer, sport:, name: "Mon itinéraire")
      first = create(:segment, user: viewer, sport:, name: "Première étoile")
      create(:segment, user: viewer, sport:, name: "Pas une étoile")
      create(:segment_favorite, user: viewer, segment: first, created_at: 2.days.ago)
      create(:segment_favorite, user: viewer, segment: route)

      get segments_path(tab: "favorites")
      names = Nokogiri::HTML(response.body).css("table.allure-segment-table tbody tr .allure-table-title a").map(&:text)

      expect(names).to eq([ "Mon itinéraire", "Première étoile" ])
    end

    it "hides a starred course the viewer can no longer read" do
      hidden_owner = create(:user)
      hidden = create(:segment, user: hidden_owner, sport:, name: "Col disparu")
      create(:segment_favorite, user: viewer, segment: hidden)

      get segments_path(tab: "favorites")

      expect(response.body).not_to include("Col disparu")
      expect(response.body).to include(I18n.t("segments.index.favorites_empty.title"))
    end
  end
end
