# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Styleguide" do
  it "renders every component section with both themes and locales" do
    create(:sport, slug: "guide_sport", label: "Guide Sport", colour_group: "run")

    get styleguide_path

    expect(response).to have_http_status(:ok)
    %w[cards tiles buttons badges avatars tables filters alerts toasts modal states remote sports icons contrast].each do |section|
      expect(response.body).to include(%(id="sg-#{section}"))
    end
    expect(response.body.scan(/<h1[\s>]/).size).to eq(1)
    expect(response.body).to include('id="toasts"', 'id="confirm-modal"')
    expect(response.body).to include('viewBox="0 0 1000 1000"', "allure-record-badge", "allure-card-list")
    expect(response.body).to include('id="sg-filters-body"', "filter-toggle", "form-select-sm", "form-control-sm")
    expect(response.body).not_to include("ti-run")
  end

  it "renders seven metric tile cases and an alignment pair through the shared partial in every locale" do
    expected_cases = %w[normal compact long_text text_value record absent caption alignment]

    %w[fr en de es nl].each do |locale|
      get styleguide_path(locale:)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body.at_css("#sg-tiles")
      sections = page.css("[data-styleguide-tile-case]")
      expect(sections.map { |section| section["data-styleguide-tile-case"] }).to eq(expected_cases)

      sections.each do |section|
        key = section["data-styleguide-tile-case"]
        expect(section.at_css("h3").text.strip).to eq(I18n.t("styleguide.tiles.cases.#{key}", locale:))
        tiles = section.css(".allure-metric-tile")
        expect(tiles).not_to be_empty
        tiles.each do |tile|
          expect(tile.at_css("dd.allure-metric-value")).to be_present
          expected_children = tile.at_css("dd.allure-metric-caption") ? %w[dt dd dd] : %w[dt dd]
          expect(tile.element_children.map(&:name)).to eq(expected_children)
        end
      end

      expect(page.at_css('[data-styleguide-tile-case="normal"] dd small')).to be_present
      expect(page.at_css('[data-styleguide-tile-case="compact"] dl')["class"]).to include("allure-feed-metrics")

      long_text = page.at_css('[data-styleguide-tile-case="long_text"]')
      expect(long_text.text).to include(I18n.t("workouts.show.metrics.grade_adjusted_pace", locale:), "60000000:00")
      expect(long_text.at_css("dd.allure-metric-value > small")).to be_present

      text_value = page.at_css('[data-styleguide-tile-case="text_value"] dd.allure-metric-value')
      expect(text_value.text).to eq(I18n.t("segments.listing.unranked", locale:))
      expect(text_value.at_css("small")).to be_nil

      record = page.at_css('[data-styleguide-tile-case="record"]')
      expect(record.at_css(".card-stamp .ti-trophy")).to be_present
      expect(record.at_css(".visually-hidden").text).to include(I18n.t("records.types.fd", locale:))

      absent = page.at_css('[data-styleguide-tile-case="absent"] dd span[aria-label]')
      expect(absent.text).to eq("—")
      expect(absent["aria-label"]).to eq(I18n.t("workouts.show.metrics.not_recorded", locale:))

      caption = page.at_css('[data-styleguide-tile-case="caption"] dd.allure-metric-caption')
      expected_caption = I18n.t("segments.details.category_rank", rank: 1, total: 4,
                                category: I18n.t("segments.leaderboard.categories.women", locale:), locale:)
      expect(caption.text).to eq(expected_caption)

      alignment = page.at_css('[data-styleguide-tile-case="alignment"]')
      tiles = alignment.css(".allure-metric-tile")
      expect(tiles.size).to eq(2)
      expect(tiles[0].at_css("dd.allure-metric-caption")).to be_nil
      expect(tiles[1].at_css("dd.allure-metric-caption")).to be_present
      expect(tiles[0].parent).to equal(tiles[1].parent)
    end
  end

  it "renders the loading skeleton at a real content shape" do
    get styleguide_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("placeholder-glow", "allure-secondary-metrics")
    expect(response.body).to include(%(role="status">#{I18n.t("styleguide.states.loading")}))
  end

  it "shows the publication badge in every state, scheduled in both audience tints, in both fits" do
    get styleguide_path

    expect(response).to have_http_status(:ok)
    page = response.parsed_body.at_css("#sg-badges")
    expect(page.css("[data-audience-state].allure-badge-responsive").size).to eq(5)
    expect(page.css("[data-audience-state].allure-badge-icon").size).to eq(5)
    expect(page.text).to include(I18n.t("styleguide.badges.icon_only"))
    PublicationBadgeHelper::STATES.each_key do |state|
      expect(page.at_css(%([data-audience-state="#{state}"].allure-badge-responsive))).to be_present
      expect(page.at_css(%([data-audience-state="#{state}"].allure-badge-icon))).to be_present
    end
    expect(page.at_css('[data-audience-state="scheduled"][data-audience="followers"].bg-info-lt')).to be_present
    expect(page.at_css('[data-audience-state="scheduled"][data-audience="public"].bg-success-lt')).to be_present
  end

  it "renders the sport wall and the demo hooks" do
    get styleguide_path(locale: "en")

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Component guide")
    expect(response.body).to include("data-controller=\"styleguide\"", "data-confirm-title")
  end

  it "stays out of the navigation tree" do
    get feed_path

    expect(response.body).not_to include(styleguide_path)
  end

  it "answers 404 in production" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

    get styleguide_path

    expect(response).to have_http_status(:not_found)
  end
end
