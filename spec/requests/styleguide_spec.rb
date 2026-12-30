# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Styleguide" do
  def styleguide_header_case(page, name)
    page.at_css(%(#sg-page-headers [data-styleguide-header-case="#{name}"]))
  end

  it "renders every component section with both themes and locales" do
    create(:sport, slug: "guide_sport", label: "Guide Sport", colour_group: "run")

    get styleguide_path

    expect(response).to have_http_status(:ok)
    %w[page-headers cards tiles analysis-tabs buttons badges avatars section-hub tables filters fields alerts toasts modal states remote sports icons contrast].each do |section|
      expect(response.body).to include(%(id="sg-#{section}"))
    end
    expect(response.body.scan(/<h1[\s>]/).size).to eq(1)
    expect(response.body).to include('id="toasts"', 'id="confirm-modal"')
    expect(response.body).to include('viewBox="0 0 1000 1000"', "allure-record-badge", "allure-card-list")
    expect(response.body).to include('id="sg-filters-body"', "filter-toggle", "form-select-sm", "form-control-sm")
    expect(response.body).not_to include("ti-run")
  end

  it "renders the sport filter, sort header, phone bar and zone bar samples" do
    catalog_sport("running")

    get styleguide_path(locale: "en")

    page = response.parsed_body
    expect(page.css("#sg-sport-filter .allure-sport-filter__count")).not_to be_empty
    expect(page.css("#sg-sport-filter input.form-selectgroup-input[checked]").size).to eq(1)
    expect(page.css("#sg-sort-header .allure-sort-link--active").size).to eq(1)
    expect(page.css("#sg-bottom-bar nav.bottom-bar.position-static .bottom-bar-item").size).to eq(5)
    expect(page.css("#sg-bottom-bar .bottom-bar-item.active[aria-current='page']").size).to eq(1)
    expect(page.css("#sg-heart-rate-zones .allure-zone-bar .progress-bar").map { |bar| bar.text.strip })
      .to eq(%w[Z1 Z2 Z3 Z4 Z5])
  end

  it "renders the section hub, the long one-word title and the fit table samples" do
    get styleguide_path(locale: "de")

    page = response.parsed_body
    hub = page.at_css("#sg-section-hub .settings-hub")
    items = hub.css("a.list-group-item")
    expect(items.size).to eq(2)
    expect(items[0].text).not_to include("@")
    expect(items[1].text).to include("marie-charlotte.vandenberghe@example.org")
    expect(items[1].at_css(".badge").text).to eq(I18n.t("settings.connections.states.mfa_pending", locale: "de"))

    long_word = styleguide_header_case(page, "long_word")
    expect(long_word.at_css("h3.page-title").text).to eq(I18n.t("notifications.title", locale: "de"))
    expect(long_word.at_css(".allure-page-header__actions .btn").text).to eq(I18n.t("equipments.actions.edit", locale: "de"))

    fit = page.at_css("#sg-tables .allure-fit.allure-fit--wide")
    table = fit.at_css(".allure-fit-table table")
    expect(table.css("thead th").size).to eq(5)
    expect(table.css("tbody tr").size).to eq(2)
    expect(fit.css(".allure-fit-list > li").size).to eq(2)
  end

  it "renders multi-step and single-step progress indicators" do
    get styleguide_path

    expect(response).to have_http_status(:ok)
    page = response.parsed_body.at_css("#sg-setup-progress")
    cases = page.css("section")
    expect(cases.length).to eq(2)
    expect(cases[0].css("ol.steps.steps-counter > li.step-item").length).to eq(3)
    expect(cases[0].at_css("li.step-item.active")).to be_present
    expect(cases[0].at_css("[aria-current='step']")["href"]).to eq(setup_path(step: :sports))
    expect(cases[1].css("ol.steps.steps-counter > li.step-item").length).to eq(1)
    expect(cases[1].at_css("li.step-item.active")).to be_present
    expect(cases[1].at_css("[aria-current='step']")["href"]).to eq(setup_path(step: :sports))
  end

  it "renders the setup emblems and dialog card without a preview well" do
    get styleguide_path

    expect(response).to have_http_status(:ok)
    page = response.parsed_body
    emblems = page.css("#sg-setup-emblems .setup-step__emblem")
    expect(emblems.length).to eq(6)
    SetupController::STEP_EMBLEMS.each_value do |glyph|
      expect(page.at_css("#sg-setup-emblems .setup-step__emblem .ti-#{glyph}")).to be_present
    end
    expect(page.at_css("#sg-setup-preview-sample")).to be_nil
    expect(page.css(".setup-preview")).to be_empty

    dialog = page.at_css("#sg-setup-dialog .setup-dialog")
    expect(dialog.at_css(".setup-dialog__title").name).to eq("h3")
    expect(dialog.at_css(".setup-dialog__title").text).to eq(I18n.t("setup.title"))
    expect(dialog.at_css(".setup-dialog__back-link")["href"]).to eq(setup_path(step: :preferences))
    expect(dialog.at_css(".setup-dialog__close-link")["aria-label"]).to eq(I18n.t("setup.dialog.close"))
    expect(dialog.at_css(".form-footer")["class"]).to include("setup-actions")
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

  it "renders a narrow card with four metric tiles and one caption" do
    get styleguide_path(locale: "en")

    card = response.parsed_body.at_css("#sg-narrow-metrics")
    expect(card["class"]).to include("allure-styleguide-card-narrow")
    tiles = card.css(".allure-primary-metrics > .allure-metric-tile")
    expect(tiles.size).to eq(4)
    expect(tiles.count { it.at_css("dd.allure-metric-caption") }).to eq(1)
  end

  it "renders the card border examples" do
    get styleguide_path

    page = response.parsed_body
    expect(page.at_css("#sg-responsive-border > .allure-fit-table + .list-group")).to be_present
    expect(page.at_css("#sg-border-top > .list-group + .border-top")).to be_present
    expect(page.at_css("#sg-bottom-bar > .card-header")["class"]).to include("border-bottom-0")
  end

  it "renders the stacked card header with a select and two arrow controls" do
    get styleguide_path

    header = response.parsed_body.at_css("#sg-stacked-card-header > .card-header")
    expect(header["class"]).to include("allure-card-header--stacked")
    expect(header.at_css("select")).to be_present
    expect(header.css("button.hub-touch-target").size).to eq(2)
  end

  it "renders the invalid field example through the form builder with its summary" do
    get styleguide_path

    page = response.parsed_body
    field = page.at_css("#sg-field-invalid")
    expect(field["class"]).to include("is-invalid")
    expect(field["aria-invalid"]).to eq("true")
    expect(field["aria-describedby"]).to include("sg-field-invalid_error")
    expect(page.at_css("#sg-field-invalid_error")).to be_present
    expect(page.at_css(".alert-danger a[href='#sg-field-invalid']")).to be_present
  end

  it "renders every alert type with titled, linked, dismissible and wrapping samples" do
    get styleguide_path

    page = response.parsed_body
    alerts = page.css("#sg-alerts .alert")
    expect(alerts.map { |alert| alert["class"].to_s.split.grep(/\Aalert-(info|warning|danger|success|secondary)\z/) }.flatten).to include(
      "alert-info", "alert-warning", "alert-danger", "alert-success", "alert-secondary"
    )
    expect(page.at_css("#sg-alerts .alert-title")).to be_present
    expect(page.at_css("#sg-alerts .btn-close")).to be_present
    expect(page.at_css("#sg-alert-long")).to be_present

    button_links = page.css("#sg-alerts .alert a.btn")
    expect(button_links).to be_present
    expect(button_links).to all(satisfy { |link| !link["class"].to_s.split.include?("alert-link") })

    text_links = page.css("#sg-alerts .alert a:not(.btn):not(.btn-close)")
    expect(text_links).to be_present
    expect(text_links).to all(satisfy { |link| link["class"].to_s.split.include?("alert-link") })
  end

  it "renders the real analysis card over ten synthetic tabs" do
    get styleguide_path(locale: "de")

    card = response.parsed_body.at_css("#sg-analysis-tabs .allure-analysis-card[data-controller='workout-tabs']")
    tabs = card.css("[role=tablist] [role=tab]")
    expect(tabs.size).to eq(10)
    expect(tabs.first.text).to include(I18n.t("workouts.show.laps.tabs.segments", locale: "de"))
    expect(tabs.first.at_css(".badge").text).to eq("3")
    expect(card.css("[role=tabpanel]").map { |pane| pane["id"] }).to eq(tabs.map { |tab| tab["aria-controls"] })
    expect(card.css("[role=tabpanel]:not([hidden])").size).to eq(1)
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

  it "shows every import entry status in the badge section, work in progress in blue" do
    get styleguide_path(locale: "en")

    badges = response.parsed_body.at_css("#sg-badges")
    texts = badges.css(".badge").map { |badge| badge.text.strip }
    WorkoutImportsHelper::ENTRY_STATUS_STYLES.each_key do |status|
      expect(texts).to include(I18n.t("workouts.batch_import.entries.labels.#{status}", locale: "en"))
    end
    processing = I18n.t("workouts.batch_import.entries.labels.processing", locale: "en")
    expect(badges.css(".badge.bg-info-lt").map { |badge| badge.text.strip }).to include(processing)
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

  it "renders the workout header example without a sport catalog" do
    allow(Sport).to receive(:catalog_order).and_return(Sport.none)

    get styleguide_path(locale: "en")

    expect(response).to have_http_status(:ok)
    workout = styleguide_header_case(response.parsed_body, "workout")
    expect(workout.at_css("h3.page-title")).to be_present
    expect(workout.at_css(".sport-tile")).to be_nil
    expect(workout.at_css(".allure-page-header__metadata")&.text).to eq(I18n.t("styleguide.page_headers.metadata.workout", locale: "en"))
  end

  I18n.available_locales.each do |locale|
    it "renders translated header examples and the current language in #{locale}" do
      catalog_sport("running")

      get styleguide_path(locale:)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      title = I18n.t("styleguide.title", locale:)
      expect(page.css("h1").size).to eq(1)
      expect(page.at_css("h1").text).to eq(title)
      expect(page.at_css("title").text).to eq("#{title} · #{I18n.t("app.name", locale:)}")

      names = %w[plain parent object person service long_word workout display]
      cases = page.css("#sg-page-headers [data-styleguide-header-case]")
      expect(cases.map { |example| [ example["data-styleguide-header-case"], example.at_css("p").text ] }).to eq(
        names.map { |name| [ name, I18n.t("styleguide.page_headers.cases.#{name}", locale:) ] }
      )

      language = page.at_css(".allure-page-header__actions--display nav.nav-segmented")
      expect(language).to be_present
      expect(language["class"]).to include("allure-styleguide-language-nav")
      current = language.at_css("a.active[aria-current='true']")
      expect(current["class"]).to include("nav-link")
      expect(current["class"]).not_to include("btn-primary")
      expect(language["aria-label"]).to eq(I18n.t("language_switcher.label", locale:))
      expect(language.css("a[hreflang]").size).to eq(5)
      expect([ current&.[]("hreflang"), current&.[]("lang") ]).to eq([ locale.to_s, locale.to_s ])

      workout = styleguide_header_case(page, "workout")
      primary = workout.at_css(".btn-primary")
      expect([ primary.text, primary["href"] ]).to eq(
        [ I18n.t("workouts.show.create_segment", locale:), new_segment_path ]
      )
      expect(workout.at_css("button[data-bs-toggle='dropdown']")["aria-label"])
        .to eq(I18n.t("common.more_actions", locale:))
    end
  end

  it "preserves the locale and display in the inert confirmation GET" do
    catalog_sport("running")

    get styleguide_path(locale: "de", view: "table")

    confirmation = styleguide_header_case(response.parsed_body, "object").at_css("form[data-confirm-title]")
    expect(confirmation["method"]).to eq("get")
    expect(confirmation["action"]).to eq(styleguide_path(anchor: "sg-page-headers"))
    expect(confirmation.css("input[type='hidden']").to_h { |field| [ field["name"], field["value"] ] }).to eq(
      "locale" => "de", "view" => "table"
    )
    expect(confirmation.at_css("button.text-danger")).to be_present

    get styleguide_path(locale: "de", view: "card")

    confirmation = styleguide_header_case(response.parsed_body, "object").at_css("form[data-confirm-title]")
    expect(confirmation.css("input[type='hidden']").to_h { |field| [ field["name"], field["value"] ] }).to eq(
      "locale" => "de"
    )
  end

  it "keeps marks, responsive actions and display state coherent" do
    catalog_sport("running")

    get styleguide_path(locale: "en", view: "table")

    expect(response).to have_http_status(:ok)
    page = response.parsed_body
    person = styleguide_header_case(page, "person")
    service = styleguide_header_case(page, "service")
    workout = styleguide_header_case(page, "workout")
    display = styleguide_header_case(page, "display")

    expect(person.at_css(".avatar-lg")).to be_present
    expect(service.at_css(".import-source-icon svg")).to be_present
    expect(workout.at_css(".sport-tile.avatar-md")).to be_present

    primary = workout.at_css(".allure-page-header__actions > .btn-primary")
    secondary = workout.at_css(".allure-page-header__actions > .btn-outline-secondary")
    overflow = workout.at_css(".allure-page-header__actions > .allure-page-header__overflow")
    expect(workout.at_css(".allure-page-header__actions").element_children.to_a).to eq([ primary, secondary, overflow ])
    expect(secondary["class"]).to include("d-none", "d-md-inline-flex")
    expect(workout.at_css(".dropdown-item.d-md-none").text).to eq(secondary.text)
    expect(secondary["href"]).to eq(styleguide_path(locale: "en", anchor: "sg-page-headers"))

    selected = display.at_css("a.active[aria-current='true']")
    expect(selected.text).to eq(I18n.t("workouts.index.view.table", locale: "en"))
    expect(selected["href"]).to eq(styleguide_path(locale: "en", view: "table", anchor: "sg-page-headers"))
  end
end
