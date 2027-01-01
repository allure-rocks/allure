# frozen_string_literal: true

require "rails_helper"
require "digest"
require "rexml/document"
require "vips"

RSpec.describe Stats::YearReviewImage do
  let(:content) { build_content }

  def build_content(**overrides)
    values = {
      year: 2026,
      headline: "Ton année en mouvement",
      subtitle: "déjà plein de beaux kilomètres",
      account_name: "Marie Dupont",
      figures: [
        { value: "12 486 km", label: "distance parcourue" },
        { value: "184", label: "sorties" },
        { value: "86 420 m", label: "dénivelé positif" },
        { value: "312 h", label: "temps en mouvement" }
      ],
      sports: [
        { label: "Vélo de route", share: 0.56, share_label: "56 %" },
        { label: "Course à pied", share: 0.31, share_label: "31 %" },
        { label: "Randonnée", share: 0.13, share_label: "13 %" }
      ],
      months: [ 0.18, 0.32, 0.48, 0.62, 0.88, 1.0, 0.76, 0.58, 0.42, 0.66, 0.36, 0.22 ],
      comparison: "Tu as parcouru 18 % de distance en plus que l’an dernier.",
      notice: "Les activités non publiées sont comptées dans ce bilan.",
      brand_line: "allure. · ton année, rien qu’à toi"
    }.merge(overrides)
    described_class::Content.new(**values)
  end

  def renderer(format: "square", style: "aurora", value: content)
    described_class.new(content: value, format:, style:)
  end

  def render(format: "square", style: "aurora", value: content)
    renderer(format:, style:, value:).call
  end

  def image(bytes)
    Vips::Image.new_from_buffer(bytes, "")
  end

  def text_node(document, value)
    document.elements.to_a("//text").find { |element| element.text.to_s == value }
  end

  let(:fonts) { Allure::Stats::YearReviewImage::Fonts }
  let(:text_metrics) { Allure::Stats::YearReviewImage::Text }

  # The pixels librsvg inks for one generated <text> element, alone on a canvas
  # wider than the image so that an overflow is measured rather than clipped.
  def ink(node, family: nil)
    copy = node.deep_clone
    copy.add_attribute("font-family", family) if family
    copy.add_attribute("x", (copy.attributes["x"].to_f + 1000).to_s)
    copy.add_attribute("fill", "#000000") if copy.attributes["fill"] == "none"
    svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="3080" height="1920">#{copy}</svg>)
    described_class::SVG_RENDER_MUTEX.synchronize do
      Vips.block("VipsForeignLoadSvg", false)
      left, top, width, height = Vips::Image.svgload_buffer(svg).extract_band(3).find_trim(background: [ 0 ], threshold: 8)
      { left: left - 1000, top:, width:, height: }
    ensure
      Vips.block("VipsForeignLoadSvg", true)
    end
  end

  def with_fresh_font_detection
    variable = described_class::FONT_THREAD_VARIABLE
    previous = Thread.current.thread_variable_get(variable)
    Thread.current.thread_variable_set(variable, nil)
    yield
  ensure
    Thread.current.thread_variable_set(variable, previous)
  end

  def expect_text_inside_boxes(value, family)
    described_class::FORMATS.product(described_class::STYLES).each do |format, style|
      document = REXML::Document.new(renderer(format:, style:, value:).send(:svg))
      document.elements.to_a("//text").each do |node|
        next if node.elements["tspan"]

        string = node.text.to_s
        size = node.attributes["font-size"].to_f
        tracking = node.attributes["letter-spacing"].to_f / size
        measured = text_metrics.width(string, size, font: family, tracking:)
        drawn = ink(node)
        where = "#{format}/#{style} #{family}: #{string.inspect}"
        expect(node.attributes["font-family"]).to eq(family)
        expect(drawn[:width]).to be <= measured + 2, "#{where} inks #{drawn[:width]}px, measured #{measured.round}px"
        expect(drawn[:left]).to be >= 0, "#{where} starts outside the canvas"
        expect(drawn[:left] + drawn[:width]).to be <= 1080, "#{where} ends outside the canvas"
      end
    end
  end

  def long_german_content
    build_content(
      account_name: "Maximiliana " + ("WWW-very-long-name-" * 20),
      headline: "Dein Jahr in Bewegung – " + ("jeder Kilometer zählt " * 8),
      subtitle: "ÄÖÜ ẞ œŒ ¿¡ «Ωmega» Жизнь 東京 😀 " * 4,
      figures: [ { value: "1\u202f234\u202f567 km", label: "zurückgelegte Gesamtstrecke" } ] +
        Array.new(3) { { value: "88\u202f888\u202f888 mm", label: "Höhenmeter insgesamt MMMMMMMMMMMMMMMMMMMM" } },
      sports: Array.new(3) { { label: "Rennradfahren und Gravel WWWWWWWWWWWWWWWW", share: 1.0, share_label: "100 %" } },
      comparison: "Du hast in diesem Jahr deutlich mehr Kilometer gesammelt als im gesamten Vorjahr." * 3,
      notice: "Nicht veröffentlichte Aktivitäten werden in dieser Auswertung mitgezählt." * 3,
      brand_line: "allure. · dein Jahr, nur für dich, und noch viel mehr Text dahinter"
    )
  end

  it "defines an immutable value containing only formatted copy and ratios" do
    value = build_content(year: 2026)
    expect(value).to be_frozen
    expect(value.year).to eq("2026")
    expect(value.year).to be_frozen
    expect(value.figures).to be_frozen
    expect(value.figures.first).to be_frozen
    expect(value.figures.first.value).to be_frozen
    expect(value.sports).to be_frozen
    expect(value.sports.first.share).to eq(0.56)
    expect(value.sports.first.share_label).to eq("56 %")
    expect(value.sports.first.share_label).to be_frozen
    expect(value.months).to be_frozen
    expect(value.months.length).to eq(12)
    expect { value.year << "x" }.to raise_error(FrozenError)
    expect { value.figures << described_class::Figure.new(value: "1", label: "one") }.to raise_error(FrozenError)
  end

  it "validates collection limits and ratios" do
    expect { build_content(figures: Array.new(5) { { value: "1", label: "one" } }) }
      .to raise_error(ArgumentError, "at most four figures are supported")
    expect { build_content(sports: Array.new(4) { { label: "sport", share: 0.2, share_label: "20 %" } }) }
      .to raise_error(ArgumentError, "at most three sports are supported")
    expect { build_content(months: Array.new(11, 0.5)) }
      .to raise_error(ArgumentError, "exactly twelve month ratios are required")
    expect { build_content(months: Array.new(12, 1.1)) }
      .to raise_error(ArgumentError, "month ratio must be between 0 and 1")
    expect { build_content(sports: [ { label: "sport", share: Float::NAN, share_label: "n %" } ]) }
      .to raise_error(ArgumentError, "sport share must be between 0 and 1")
    expect { build_content(sports: [ { label: "sport", share: 0.2 } ]) }
      .to raise_error(ArgumentError, "missing share_label")
  end

  described_class::FORMATS.product(described_class::STYLES).each do |format, style|
    it "renders #{format}/#{style} as an exact-dimension PNG under 2 MB" do
      bytes = render(format:, style:)
      expect(bytes).to be_a(String)
      expect(bytes.encoding).to eq(Encoding::BINARY)
      expect(bytes.byteslice(0, 8)).to eq("\x89PNG\r\n\x1A\n".b)
      expect(bytes.bytesize).to be < 2 * 1024 * 1024
      expect([ image(bytes).width, image(bytes).height ])
        .to eq(format == "story" ? [ 1080, 1920 ] : [ 1080, 1080 ])
    end
  end

  it "rejects unknown formats and styles" do
    expect { renderer(format: "poster") }.to raise_error(ArgumentError, "invalid year review image format")
    expect { renderer(style: "sepia") }.to raise_error(ArgumentError, "invalid year review image style")
  end

  it "omits optional sections without leaving empty placeholders" do
    value = build_content(subtitle: nil, account_name: nil, comparison: nil, figures: [], sports: [])
    renderer = renderer(value:)
    svg = renderer.send(:svg)
    expect(renderer.instance_variable_get(:@sections).keys).not_to include(:figures, :sports, :comparison)
    expect(svg).not_to include("nil")
    expect(svg.scan(/<text/).length).to be_positive
    expect(image(renderer.call).width).to eq(1080)
  end

  it "escapes hostile XML text, removes controls and renders emoji and long names" do
    hostile = build_content(
      headline: "<script>alert(\"&\")</script> \u0000\u0001😀",
      account_name: "<script>&\u0002😀" + ("x" * 200),
      figures: [ { value: "1 234 567 km & <mi>", label: "distance\u0003😀" } ],
      sports: [ { label: "<b>Vélo</b> & 😀", share: 0.5, share_label: "50 % & 😀" } ],
      comparison: "A & B < C\u0004😀",
      notice: "Notice\u0005 & <unpublished>😀",
      brand_line: "allure. & <script>😀"
    )
    renderer = renderer(value: hostile)
    svg = renderer.send(:svg)
    bytes = renderer.call

    expect(svg).to include("&lt;script&gt;")
    expect(svg).to include("&amp;")
    expect(svg).not_to include("<script>")
    expect(svg).not_to match(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/)
    expect(bytes.byteslice(0, 8)).to eq("\x89PNG\r\n\x1A\n".b)
    expect(image(bytes).width).to eq(1080)
  end

  it "keeps measured and generated text inside the canvas and story safe area" do
    long = build_content(
      account_name: "Maximiliana " + ("very-long-name-" * 20),
      headline: "Dein Jahr in Bewegung – " + ("jeder Kilometer zählt " * 8),
      figures: [ { value: "1 234 567 km", label: "zurückgelegte Gesamtstrecke" } ],
      sports: [ { label: "Rennradfahren und Gravel", share: 0.56, share_label: "56 %" } ],
      comparison: "Du hast in diesem Jahr deutlich mehr Kilometer gesammelt als im gesamten Vorjahr.",
      notice: "Nicht veröffentlichte Aktivitäten werden in dieser Auswertung mitgezählt."
    )
    text = Allure::Stats::YearReviewImage::Text
    fit = text.fit("1 234 567 km", max_width: 220, max_size: 70, min_size: 9)
    expect(fit.width).to be <= 220 + text::EPSILON
    expect(text.width(fit.text, fit.size)).to be <= 220 + text::EPSILON

    described_class::FORMATS.product(described_class::STYLES).each do |format, style|
      document = REXML::Document.new(renderer(format:, style:, value: long).send(:svg))
      document.elements.each("//text") do |element|
        x = element.attributes["x"].to_f
        y = element.attributes["y"].to_f
        size = element.attributes["font-size"].to_f
        value = element.text.to_s
        width = text.width(value, size, tracking: element.attributes["letter-spacing"].to_f / size)
        left = case element.attributes["text-anchor"]
        when "middle" then x - (width / 2)
        when "end" then x - width
        else x
        end
        expect(left).to be >= 0, "#{format}/#{style} text starts outside canvas: #{value.inspect}"
        expect(left + width).to be <= 1080, "#{format}/#{style} text ends outside canvas: #{value.inspect}"
        if format == "story"
          expect(y).to be_between(250, 1670), "story text outside safe area: #{value.inspect}"
        else
          expect(y).to be_between(0, 1080)
        end
      end
    end
  end

  it "leaves clear ink gaps after the year shadow and between headline and subtitle" do
    described_class::FORMATS.product(described_class::STYLES).each do |format, style|
      document = REXML::Document.new(renderer(format:, style:).send(:svg))
      shadow = text_node(document, "2026")
      headline = text_node(document, "Ton année en mouvement")
      subtitle = text_node(document, "déjà plein de beaux kilomètres")
      headline_size = headline.attributes["font-size"].to_f
      subtitle_size = subtitle.attributes["font-size"].to_f
      shadow_bottom = shadow.attributes["y"].to_f
      headline_top = headline.attributes["y"].to_f - headline_size * 0.78
      expect(headline_top - shadow_bottom).to be >= (format == "story" ? 28 : 18),
        "year/headline collision in #{format}/#{style}"

      ink_gap = subtitle.attributes["y"].to_f - headline.attributes["y"].to_f -
        headline_size * 0.20 - subtitle_size * 0.78
      expect(ink_gap).to be >= (format == "story" ? 12 : 16),
        "headline/subtitle collision in #{format}/#{style}"
    end
  end

  it "fits a two-line German headline and subtitle above the figures" do
    value = build_content(
      headline: "Dein Jahr in Bewegung – jeder Kilometer zählt und jeder neue Tag zählt auch",
      subtitle: "bisher eine großartige Saison"
    )
    described_class::FORMATS.product(described_class::STYLES).each do |format, style|
      renderer = renderer(format:, style:, value:)
      document = REXML::Document.new(renderer.send(:svg))
      headline_lines = document.elements.to_a("//text").select do |element|
        element.text.to_s.match?(/Dein|Jahr|Bewegung|Kilometer|zählt|Tag|auch/)
      end
      expect(headline_lines.length).to eq(2), "expected two headline lines in #{format}/#{style}"
      subtitle = text_node(document, "bisher eine großartige Saison")
      subtitle_bottom = subtitle.attributes["y"].to_f + subtitle.attributes["font-size"].to_f * 0.22
      figures_y = renderer.send(:section, :figures).y
      expect(figures_y - subtitle_bottom).to be >= (format == "story" ? 24 : 18),
        "German hero overflows in #{format}/#{style}"
    end
  end

  it "keeps the editorial page background continuous" do
    described_class::FORMATS.each do |format|
      document = REXML::Document.new(renderer(format:, style: "editorial").send(:svg))
      paper = document.elements.to_a("//rect").select { |element| element.attributes["fill"] == "url(#yr-paper)" }
      expect(paper.length).to eq(1), "unexpected editorial hero band in #{format}"
      expect(paper.first.attributes["x"]).to be_nil
      bar = document.elements.to_a("//rect").find do |element|
        element.attributes["x"] == "0" && element.attributes["width"] == "22"
      end
      expected_height = format == "story" ? "1920" : "1080"
      expect(bar.attributes["height"]).to eq(expected_height)
    end
  end

  it "shares the process-wide SVG render mutex with route images" do
    expect(described_class::SVG_RENDER_MUTEX).to equal(Workouts::RouteImageRenderer::SVG_RENDER_MUTEX)
  end

  it "draws the preformatted locale-aware share label" do
    svg = renderer(format: "story", style: "aurora").send(:svg)
    expect(svg).to include(">56 %</text>")
    expect(svg).to include(">31 %</text>")
    expect(svg).not_to include(">56%</text>")
  end

  it "draws the aurora card accent as a rect rather than a zero-height gradient stroke" do
    document = REXML::Document.new(renderer(format: "story", style: "aurora").send(:svg))
    accent = document.elements.to_a("//rect").find do |element|
      element.attributes["fill"] == "url(#yr-rose)" && element.attributes["height"] == "5"
    end
    expect(accent).not_to be_nil
    expect(document.elements.to_a("//path").none? { |element| element.attributes["stroke"] == "url(#yr-rose)" }).to be(true)
  end

  it "makes the year monumental and the first figure at least twice the compact figures" do
    described_class::FORMATS.product(described_class::STYLES).each do |format, style|
      document = REXML::Document.new(renderer(format:, style:).send(:svg))
      year = text_node(document, "2026")
      year_size = year.attributes["font-size"].to_f
      expect(year_size).to be_between(format == "story" ? 330 : 300, format == "story" ? 400 : 390)
      expect(ink(year)[:width]).to be >= 920, "the year does not fill the width in #{format}/#{style}"

      distance_size = text_node(document, "12 486 km").attributes["font-size"].to_f
      other_sizes = [ "184", "86 420 m", "312 h" ].map do |value|
        text_node(document, value).attributes["font-size"].to_f
      end
      expect(distance_size).to be >= 2 * other_sizes.max, "weak figure hierarchy in #{format}/#{style}"
    end
  end

  it "drops sports in square to preserve breathing room but keeps them in story" do
    square = renderer(format: "square", style: "aurora").send(:svg)
    story = renderer(format: "story", style: "aurora").send(:svg)
    expect(square).not_to include("Vélo de route")
    expect(square).to include("Tu as parcouru")
    expect(story).to include("Vélo de route")
  end

  describe "the bundled Inter font" do
    let(:path) { Pathname(Allure::Stats::YearReviewImage::Fonts::INTER_PATH) }

    it "is the unmodified release file, with its licence" do
      expect(Digest::SHA256.file(path).hexdigest)
        .to eq("288316099b1e0a47a4716d159098005eef7c0066921f34e3200393dbdb01947f")
      expect(path.dirname.join("SOURCE.md").read).to include(Digest::SHA256.file(path).hexdigest)
      expect(path.dirname.join("LICENSE.txt").read).to include("SIL OPEN FONT LICENSE Version 1.1")
    end

    it "ships in a directory the production image copies, and is never served" do
      relative = path.relative_path_from(Rails.root).to_s
      dockerfile = Rails.root.join("Dockerfile").read
      ignored = Rails.root.join(".dockerignore").read.lines.map(&:strip)

      expect(relative).to start_with("lib/")
      expect(dockerfile).to include("COPY lib ./lib").and include("/rails/lib /rails/lib")
      expect(ignored.grep(%r{\A/?lib\b|\.ttf})).to be_empty
    end

    it "has a width table generated from it and from the DejaVu fallback" do
      script = Rails.root.join("script/generate-year-review-font-widths").to_s
      generated = IO.popen([ RbConfig.ruby, script ], &:read)

      expect(generated.force_encoding(Encoding::UTF_8))
        .to eq(Rails.root.join("lib/allure/stats/year_review_image/widths.rb").read)
    end

    it "is what librsvg draws, in the main thread and in a new one" do
      expect(described_class.font_family).to eq("Inter")

      value = text_node(REXML::Document.new(renderer.send(:svg)), "12 486 km")
      expect(value.attributes["font-family"]).to eq("Inter")
      inter = ink(value)
      expect(inter).not_to eq(ink(value, family: "DejaVu Sans"))
      expect(inter).not_to eq(ink(value, family: "No Such Family"))
      expect(Thread.new { ink(value) }.value).to eq(inter)
      expect(Thread.new { render }.value).to eq(render)
    end

    it "leaves the generic family of the route images alone" do
      value = text_node(REXML::Document.new(renderer.send(:svg)), "12 486 km")

      expect(ink(value, family: "sans-serif")).not_to eq(ink(value, family: "Inter"))
    end

    it "draws the wordmark in the style's ink with a rose full stop and tight tracking" do
      { "aurora" => [ "#ffffff", "#c5426c" ], "editorial" => [ "#24202a", "#c5426c" ],
        "pop" => [ "#202c51", "#a92f58" ] }.each do |style, (ink_colour, rose)|
        document = REXML::Document.new(renderer(format: "story", style:).send(:svg))
        word = text_node(document, "allure")

        expect(word.attributes["fill"]).to eq(ink_colour)
        expect(word.attributes["letter-spacing"].to_f).to be_within(0.01).of(-0.03 * word.attributes["font-size"].to_f)
        expect(word.elements["tspan"].text).to eq(".")
        expect(word.elements["tspan"].attributes["fill"]).to eq(rose)
      end
    end

    it "keeps long and hostile text inside its box" do
      expect_text_inside_boxes(long_german_content, "Inter")
    end

    it "falls back to DejaVu Sans, still inside its boxes, when Fontconfig refuses the file" do
      registered = fonts.instance_variable_get(:@registered)
      fonts.instance_variable_set(:@registered, false)
      allow(fonts::Fontconfig).to receive(:add_font).and_return(false)
      allow(Rails.logger).to receive(:warn)

      with_fresh_font_detection do
        expect(fonts.register).to be(false)
        expect(described_class.font_family).to eq("DejaVu Sans")
        expect(Rails.logger).to have_received(:warn).with(/fall back to DejaVu Sans/).at_least(:once)
        expect_text_inside_boxes(long_german_content, "DejaVu Sans")
        expect(image(render(format: "story", style: "pop")).height).to eq(1920)
      end
    ensure
      fonts.instance_variable_set(:@registered, registered)
    end

    it "survives a missing Fontconfig library or font file" do
      registered = fonts.instance_variable_get(:@registered)
      fonts.instance_variable_set(:@registered, false)

      expect(fonts.register("/no/such/font.ttf")).to be(false)
      allow(fonts::Fontconfig).to receive(:add_font).and_raise(LoadError, "libfontconfig.so.1")
      expect(fonts.register).to be(false)
    ensure
      fonts.instance_variable_set(:@registered, registered)
    end

    it "falls back when the registration succeeds but librsvg does not draw Inter" do
      allow(described_class).to receive(:probe).and_return("same pixels")

      with_fresh_font_detection do
        expect(described_class.font_family).to eq("DejaVu Sans")
      end
    end
  end

  it "is deterministic and reblocks the SVG loader after rendering" do
    first = render(format: "story", style: "pop")
    second = render(format: "story", style: "pop")
    expect(Digest::SHA256.hexdigest(first)).to eq(Digest::SHA256.hexdigest(second))
    svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><rect width="4" height="4"/></svg>)
    expect { Vips::Image.new_from_buffer(svg, "").avg }.to raise_error(Vips::Error)
  end
end
