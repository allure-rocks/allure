# frozen_string_literal: true

require "rails_helper"

RSpec.describe "shared/page_header", type: :view do # rubocop:disable RSpec/DescribeClass
  def render_header(**locals)
    render partial: "shared/page_header", locals: locals
  end

  def html_fragment(html)
    Nokogiri::HTML5.fragment(html)
  end

  def header_fragment
    html_fragment(view.content_for(:page_header))
  end

  def document_title_text
    html_fragment("<title>#{view.page_title}</title>").at_css("title")&.text
  end

  it "renders a title-only header and owns the document and page-header titles" do
    render_header(title: "Équipements")
    header = header_fragment

    expect(header.at_css(".allure-page-header__title > h1.page-title")&.text).to eq("Équipements")
    expect(header.css(".page-header, .allure-page-header__context, .allure-page-header__metadata, .allure-page-header__badges, .allure-page-header__places, .allure-page-header__social, .allure-page-header__details, .allure-page-header__actions")).to be_empty
    expect(rendered).to be_blank
    expect(view.content_for(:title)).to eq("Équipements")
    expect(view.page_title).to eq("Équipements · Allure")
  end

  it "puts an optional title_id on the heading for a labelled section" do
    render_header(title: "Records", title_id: "records-title")

    heading = header_fragment.at_css("h1.page-title#records-title")
    expect(heading&.text).to eq("Records")
  end

  it "renders a readable parent link and puts the subject before its parent in the document title" do
    render_header(title: "Modifier l'équipement", parent: { label: "Hoka Speedgoat", path: "/equipments/1" })
    header = header_fragment
    parent = header.at_css(".allure-page-header > .allure-page-header__context a[href='/equipments/1']")

    expect(parent&.text&.strip).to eq("Hoka Speedgoat")
    expect(parent&.at_css("i.ti-chevron-left[aria-hidden='true']")).to be_present
    expect(header.at_css(".allure-page-header > .allure-page-header__context + .allure-page-header__main > .allure-page-header__title")).to be_present
    expect(header.css(".allure-page-header__main .allure-page-header__context")).to be_empty
    expect(document_title_text).to eq("Modifier l'équipement · Hoka Speedgoat · Allure")
  end

  it "preserves literal title and parent text exactly without interpreting or injecting markup" do
    subject = %(<Gravel> Bike <Pro> & VTC Run &amp; Ride </title><script>alert("x")</script>)
    parent = %(Run &amp; Ride <Parent>)

    render_header(title: subject, parent: { label: parent, path: "/equipments" })
    header = header_fragment
    heading = header.at_css("h1.page-title")
    parent_link = header.at_css(".allure-page-header__parent > span")

    expect(heading&.text).to eq(subject)
    expect(parent_link&.text).to eq(parent)
    expect(heading&.element_children).to be_empty
    expect(parent_link&.element_children).to be_empty
    expect(header.css("script")).to be_empty
    expect(document_title_text).to eq("#{subject} · #{parent} · Allure")
    expect(view.page_title).not_to include("</title>", "<script")
  end

  it "renders optional context, mark and detail rows in inline examples" do
    render_header(
      inline: true,
      title: "Hoka Speedgoat",
      context: "Chaussures",
      mark: view.tag.span("Subject mark", class: "subject-mark"),
      metadata: "1 240 km · 38 activités",
      badges: view.tag.span("Actif", class: "badge"),
      places: "Valmorin · Rochelune",
      social: view.tag.div("Social row", class: "allure-social-row"),
      actions: view.link_to("Modifier", "/edit", class: "btn btn-outline-secondary")
    )
    header = html_fragment(rendered)

    expect(header.at_css(".allure-page-header__title > .subject-mark + h3.page-title")&.text).to eq("Hoka Speedgoat")
    expect(header.at_css(".allure-page-header > .allure-page-header__context")&.text).to eq("Chaussures")
    expect(header.at_css(".allure-page-header__metadata")&.text).to eq("1 240 km · 38 activités")
    expect(header.at_css(".allure-page-header__main > .allure-page-header__places")&.text).to eq("Valmorin · Rochelune")
    expect(header.at_css(".allure-page-header > .allure-page-header__details > .allure-page-header__badges .badge")&.text).to eq("Actif")
    expect(header.at_css(".allure-page-header > .allure-page-header__details > .allure-page-header__social .allure-social-row")&.text).to eq("Social row")
    expect(header.at_css(".allure-page-header > .allure-page-header__context + .allure-page-header__main + .allure-page-header__actions + .allure-page-header__details")).to be_present
    expect(header.css(".allure-page-header__main .allure-page-header__badges, .allure-page-header__main .allure-page-header__social")).to be_empty
    expect(view.content_for(:title)).to be_blank
    expect(view.content_for(:page_header)).to be_blank
  end

  it "omits blank inline rows and appends a labelled native dropdown after captured actions" do
    actions = view.safe_join([
      view.link_to("Publier", "/publish", class: "btn btn-primary"),
      view.link_to("Modifier", "/edit", class: "btn btn-outline-secondary d-none d-md-inline-flex")
    ])
    menu = view.safe_join([
      view.link_to("Modifier", "/edit", class: "dropdown-item d-md-none"),
      view.button_to("Supprimer", "/delete", class: "dropdown-item text-danger")
    ])

    render_header(inline: true, title: "Sortie", metadata: " ", badges: "", actions: actions, menu: menu)
    header = html_fragment(rendered)

    expect(header.css(".allure-page-header__metadata, .allure-page-header__badges, .allure-page-header__details")).to be_empty
    expect(header.at_css(".allure-page-header__actions > a.btn-primary")).to be_present
    expect(header.at_css(".allure-page-header__actions > .allure-page-header__overflow:last-child")).to be_present
    expect(header.at_css("[data-controller='page-header-menu'][data-page-header-menu-label-value='Autres actions']:not([tabindex])")).to be_present
    button = header.at_css("button[data-bs-toggle='dropdown'][aria-expanded='false'][aria-label='Autres actions']:not([data-controller])")
    expect(button).to be_present
    expect(button&.[]("aria-haspopup")).to be_nil
    expect(header.css("[role='menu']")).to be_empty
    expect(header.at_css(".dropdown-menu.dropdown-menu-end .dropdown-item.d-md-none")&.text).to eq("Modifier")
    expect(header.at_css(".dropdown-menu.dropdown-menu-end > form > button.dropdown-item.text-danger")&.text).to eq("Supprimer")
    expect(header.css("[data-bs-toggle='tooltip']")).to be_empty
  end

  it "lets a page-wide display setting replace actions and overflow" do
    render_header(
      inline: true,
      title: "Publications",
      actions: view.link_to("Publier", "/publish"),
      menu: view.link_to("Supprimer", "/delete"),
      display: view.tag.button("Public", class: "btn btn-outline-secondary", type: "button")
    )
    header = html_fragment(rendered)

    expect(header.at_css(".allure-page-header__actions--display > button")&.text).to eq("Public")
    expect(header.css(".allure-page-header__overflow, a[href='/publish'], a[href='/delete']")).to be_empty
  end
end
