# frozen_string_literal: true

require "image_processing/vips"
require "tempfile"

module Stats
  # Render sanitized, already-translated year-review copy as a social card.
  # The caller owns data selection, formatting and translation. SVG loading is
  # serialized with the route renderer because Vips.block is process-wide.
  class YearReviewImage
    FORMATS = %w[story square].freeze
    STYLES = %w[aurora editorial pop].freeze
    DIMENSIONS = {
      "story" => { width: 1080, height: 1920, safe_top: 270, safe_bottom: 270, margin: 72 }.freeze,
      "square" => { width: 1080, height: 1080, safe_top: 54, safe_bottom: 54, margin: 56 }.freeze
    }.freeze
    # Which family librsvg actually draws, remembered per thread as Pango's font
    # maps are (Allure::Stats::YearReviewImage::Fonts).
    FONT_THREAD_VARIABLE = :allure_year_review_font
    # Inter's cap height, and the letter spacing of each size of text as a
    # fraction of it. The wordmark's is DESIGN.md §5.2's.
    CAP_HEIGHT = 0.727
    TRACKING = { wordmark: -0.03, year: -0.04, figure: -0.03, value: -0.02, headline: -0.02 }.freeze
    BRAND_ROSE = "#c5426c"
    BRAND_ROSE_DEEP = "#a92f58"
    PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b.freeze
    SVG_RENDER_MUTEX = Workouts::RouteImageRenderer::SVG_RENDER_MUTEX

    Figure = Data.define(:value, :label) do
      def initialize(value:, label:)
        super(value: value.to_s.dup.freeze, label: label.to_s.dup.freeze)
        freeze
      end
    end
    Sport = Data.define(:label, :share, :share_label) do
      def initialize(label:, share:, share_label:)
        ratio = Float(share)
        raise ArgumentError, "sport share must be between 0 and 1" unless ratio.finite? && ratio.between?(0.0, 1.0)

        super(label: label.to_s.dup.freeze, share: ratio, share_label: share_label.to_s.dup.freeze)
        freeze
      rescue TypeError, ArgumentError => error
        raise error if error.message == "sport share must be between 0 and 1"

        raise ArgumentError, "sport share must be a number"
      end
    end
    Content = Data.define(
      :year, :headline, :subtitle, :account_name,
      :figures, :sports, :months, :comparison, :notice, :brand_line
    ) do
      def initialize(year:, headline:, subtitle: nil, account_name: nil, figures: [], sports: [], months:,
                     comparison: nil, notice:, brand_line:)
        figure_rows = figures.map { |figure| Stats::YearReviewImage.coerce_figure(figure) }.freeze
        sport_rows = sports.map { |sport| Stats::YearReviewImage.coerce_sport(sport) }.freeze
        month_ratios = months.map { |ratio| Stats::YearReviewImage.coerce_ratio(ratio, "month ratio") }.freeze
        raise ArgumentError, "at most four figures are supported" if figure_rows.length > 4
        raise ArgumentError, "at most three sports are supported" if sport_rows.length > 3
        raise ArgumentError, "exactly twelve month ratios are required" unless month_ratios.length == 12

        super(
          year: year.to_s.dup.freeze,
          headline: headline.to_s.dup.freeze,
          subtitle: subtitle.nil? ? nil : subtitle.to_s.dup.freeze,
          account_name: account_name.nil? ? nil : account_name.to_s.dup.freeze,
          figures: figure_rows,
          sports: sport_rows,
          months: month_ratios,
          comparison: comparison.nil? ? nil : comparison.to_s.dup.freeze,
          notice: notice.to_s.dup.freeze,
          brand_line: brand_line.to_s.dup.freeze
        )
        freeze
      end
    end
    Section = Data.define(:key, :y, :height)

    class RenderingError < StandardError; end

    class << self
      # Inter when librsvg draws it in this thread, DejaVu Sans otherwise. A
      # refused registration is silent for librsvg, so this compares two renders.
      def font_family
        cached = Thread.current.thread_variable_get(FONT_THREAD_VARIABLE)
        return cached if cached

        fonts = Allure::Stats::YearReviewImage::Fonts
        SVG_RENDER_MUTEX.synchronize do
          family = fonts.register && inter_drawn? ? fonts::INTER : fonts::FALLBACK
          Thread.current.thread_variable_set(FONT_THREAD_VARIABLE, family)
          family
        end
      end

      def coerce_figure(value)
        return value if value.is_a?(Figure)

        Figure.new(value: fetch_value(value, :value), label: fetch_value(value, :label))
      end

      def coerce_sport(value)
        return value if value.is_a?(Sport)

        Sport.new(
          label: fetch_value(value, :label),
          share: fetch_value(value, :share),
          share_label: fetch_value(value, :share_label)
        )
      end

      def coerce_ratio(value, name)
        ratio = Float(value)
        raise ArgumentError, "#{name} must be between 0 and 1" unless ratio.finite? && ratio.between?(0.0, 1.0)

        ratio
      rescue TypeError, ArgumentError => error
        raise error if error.message.start_with?("#{name} must be between")

        raise ArgumentError, "#{name} must be a number"
      end

      private

      def inter_drawn?
        fonts = Allure::Stats::YearReviewImage::Fonts
        Vips.block("VipsForeignLoadSvg", false)
        probe(fonts::INTER) != probe(fonts::FALLBACK)
      ensure
        Vips.block("VipsForeignLoadSvg", true)
      end

      def probe(family)
        # The thread id keeps libvips' operation cache from answering with what
        # another thread drew.
        svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="120" height="40"><!--#{Thread.current.object_id}--><text x="4" y="30" font-family="#{family}" font-size="28" font-weight="700">Rag 1479</text></svg>)
        Vips::Image.svgload_buffer(svg).write_to_memory
      end

      def fetch_value(value, key)
        return value[key] if value.respond_to?(:key?) && value.key?(key)
        return value[key.to_s] if value.respond_to?(:key?) && value.key?(key.to_s)
        return value.public_send(key) if value.respond_to?(key)

        raise ArgumentError, "missing #{key}"
      end
    end

    def initialize(content:, format:, style:)
      @content = content
      @format = format.to_s
      @style = style.to_s
      raise ArgumentError, "content must be Stats::YearReviewImage::Content" unless content.is_a?(Content)
      raise ArgumentError, "invalid year review image format" unless FORMATS.include?(@format)
      raise ArgumentError, "invalid year review image style" unless STYLES.include?(@style)

      @dimensions = DIMENSIONS.fetch(@format)
      @width = @dimensions[:width]
      @height = @dimensions[:height]
      @margin = @dimensions[:margin]
      @sections = build_sections
    end

    def call
      svg_file = Tempfile.new([ "allure-year-review", ".svg" ], binmode: true)
      svg_file.write(svg)
      svg_file.rewind
      output = render_png(svg_file)
      output.rewind
      output.read.b
    rescue ArgumentError
      raise
    rescue StandardError => error
      raise RenderingError, "year review image rendering failed", cause: error
    ensure
      svg_file&.close!
      output&.close!
    end

    private

    def render_png(svg_file)
      # Untrusted uploaded SVG stays blocked. Only this generated, escaped SVG
      # unlocks the loader, while holding the mutex shared with route images.
      SVG_RENDER_MUTEX.synchronize do
        Vips.block("VipsForeignLoadSvg", false)
        ImageProcessing::Vips
          .source(svg_file)
          .convert("png")
          .saver(strip: true, compression: 9)
          .call
      ensure
        Vips.block("VipsForeignLoadSvg", true)
      end
    end

    def svg
      <<~SVG.delete("\n")
        <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}" viewBox="0 0 #{@width} #{@height}">
          <defs>#{definitions}</defs>
          #{send("#{@style}_background")}
          #{send("#{@style}_content")}
        </svg>
      SVG
    end

    def definitions
      case @style
      when "aurora"
        <<~DEFS.delete("\n")
          <linearGradient id="yr-bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#10182d"/><stop offset="0.52" stop-color="#251633"/><stop offset="1" stop-color="#511d42"/></linearGradient>
          <linearGradient id="yr-rose" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#f7a8bd"/><stop offset="1" stop-color="#c5426c"/></linearGradient>
          <linearGradient id="yr-ribbon" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="#{@width}" y2="#{@height}"><stop offset="0" stop-color="#f7a8bd" stop-opacity="0"/><stop offset=".45" stop-color="#f7a8bd" stop-opacity=".8"/><stop offset="1" stop-color="#c5426c" stop-opacity="0"/></linearGradient>
          <linearGradient id="yr-card" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffffff" stop-opacity=".13"/><stop offset="1" stop-color="#f7a8bd" stop-opacity=".035"/></linearGradient>
          <radialGradient id="yr-glow"><stop offset="0" stop-color="#c5426c" stop-opacity=".42"/><stop offset="1" stop-color="#c5426c" stop-opacity="0"/></radialGradient>
        DEFS
      when "editorial"
        <<~DEFS.delete("\n")
          <linearGradient id="yr-paper" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fbf8f3"/><stop offset="1" stop-color="#eee7de"/></linearGradient>
        DEFS
      else
        <<~DEFS.delete("\n")
          <linearGradient id="yr-sun" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffd86b"/><stop offset="1" stop-color="#f2b84b"/></linearGradient>
          <linearGradient id="yr-night" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#202c51"/><stop offset="1" stop-color="#111a35"/></linearGradient>
        DEFS
      end
    end

    def build_sections
      top = @dimensions[:safe_top]
      bottom = @height - @dimensions[:safe_bottom]
      definitions = [
        [ :header, story? ? 64 : 44, 0 ],
        [ :hero, story? ? 482 : 422, 3 ],
        [ :figures, story? ? 322 : 250, 2 ],
        [ :comparison, story? ? 60 : 48, 0 ],
        [ :sports, 128, 1 ],
        [ :months, story? ? 120 : 80, 1 ],
        [ :footer, story? ? 90 : 58, 0 ]
      ]
      definitions.reject! { |key, _, _| key == :figures && @content.figures.empty? }
      definitions.reject! { |key, _, _| key == :sports && (!story? || @content.sports.empty?) }
      definitions.reject! { |key, _, _| key == :comparison && blank?(@content.comparison) }
      gap = story? ? 19 : 14
      base_height = definitions.sum { |_, height, _| height } + gap * (definitions.length - 1)
      extra = bottom - top - base_height
      total_weight = definitions.sum { |_, _, weight| weight }.to_f
      y = top.to_f
      definitions.to_h do |key, height, weight|
        addition = extra.positive? && total_weight.positive? ? extra * weight / total_weight : 0.0
        section = Section.new(key, y, height + addition)
        y += section.height + gap
        [ key, section ]
      end
    end

    def section(key) = @sections.fetch(key)
    def blank?(value) = value.nil? || Allure::Stats::YearReviewImage::Text.sanitize(value).empty?
    def story? = @format == "story"
    # How far "pop"'s panels overflow their section, within the section gap.
    def panel_pad = story? ? 6 : 4
    def content_width = @width - (2 * @margin)
    def right = @width - @margin

    def aurora_background
      ribbon_y = @height * 0.30
      <<~SVG.delete("\n")
        <rect width="#{@width}" height="#{@height}" fill="url(#yr-bg)"/>
        <circle cx="970" cy="170" r="430" fill="url(#yr-glow)"/>
        <path d="M-160 #{n(ribbon_y)} C240 #{n(ribbon_y - 260)} 720 #{n(ribbon_y + 300)} 1240 #{n(ribbon_y - 120)}" fill="none" stroke="url(#yr-ribbon)" stroke-width="150" opacity=".13"/>
        <path d="M-160 #{n(ribbon_y)} C240 #{n(ribbon_y - 260)} 720 #{n(ribbon_y + 300)} 1240 #{n(ribbon_y - 120)}" fill="none" stroke="url(#yr-ribbon)" stroke-width="54" opacity=".23"/>
        <path d="M-160 #{n(ribbon_y)} C240 #{n(ribbon_y - 260)} 720 #{n(ribbon_y + 300)} 1240 #{n(ribbon_y - 120)}" fill="none" stroke="#f7a8bd" stroke-width="3" opacity=".42"/>
        <path d="M-120 #{n(@height * 0.72)} C300 #{n(@height * 0.58)} 760 #{n(@height * 0.86)} 1200 #{n(@height * 0.64)}" fill="none" stroke="url(#yr-ribbon)" stroke-width="84" opacity=".10"/>
        <circle cx="1010" cy="280" r="300" fill="none" stroke="#f7a8bd" stroke-opacity=".16" stroke-width="2"/>
        <circle cx="1010" cy="280" r="230" fill="none" stroke="#f7a8bd" stroke-opacity=".10" stroke-width="2"/>
      SVG
    end

    def editorial_background
      <<~SVG.delete("\n")
        <rect width="#{@width}" height="#{@height}" fill="url(#yr-paper)"/>
        <rect x="0" y="0" width="22" height="#{@height}" fill="#c5426c"/>
        <path d="M#{@width - 300} 0 H#{@width} V#{story? ? 230 : 40} Z" fill="#c5426c"/>
        <path d="M#{@width - 300} 0 L#{@width} #{story? ? 230 : 40}" fill="none" stroke="#24202a" stroke-width="3" opacity=".28"/>
        <rect x="#{@width - 74}" y="0" width="74" height="#{@height}" fill="#24202a" opacity=".035"/>
        <circle cx="#{@width - 90}" cy="#{@height - 100}" r="230" fill="none" stroke="#c5426c" stroke-width="4" opacity=".20"/>
        <circle cx="#{@width - 90}" cy="#{@height - 100}" r="164" fill="none" stroke="#24202a" stroke-width="2" opacity=".14"/>
      SVG
    end

    def pop_background
      <<~SVG.delete("\n")
        <rect width="#{@width}" height="#{@height}" fill="url(#yr-sun)"/>
        <path d="M#{@width * 0.66} 0 H#{@width} V#{@height} H#{@width * 0.46} Z" fill="url(#yr-night)"/>
        <path d="M#{@width * 0.66} 0 L#{@width * 0.46} #{@height}" fill="none" stroke="#c5426c" stroke-width="20"/>
        <circle cx="-190" cy="180" r="240" fill="#c5426c"/>
        <circle cx="-190" cy="180" r="170" fill="none" stroke="#202c51" stroke-width="4" opacity=".45"/>
        <path d="M-80 #{@height - 90} L280 #{@height - 450} L440 #{@height - 290} L80 #{@height + 70} Z" fill="#c5426c" opacity=".34"/>
        <path d="M#{@width - 230} 160 h230 M#{@width - 230} 190 h230 M#{@width - 230} 220 h230" stroke="#ffd86b" stroke-width="8" opacity=".32"/>
      SVG
    end

    def aurora_content
      [
        header(colour: "#ffffff", muted: "#f7d7e0", mark: "#f7a8bd", dot: BRAND_ROSE),
        hero(style: "aurora"),
        figures_section(style: "aurora"),
        comparison_section(colour: "#f7d7e0", accent: "#f7a8bd"),
        sports_section(style: "aurora"),
        months_section(style: "aurora"),
        footer(colour: "#f7d7e0", brand: "#ffffff", accent: "#f7a8bd")
      ].join
    end

    def editorial_content
      [
        header(colour: "#24202a", muted: "#5f5960", mark: BRAND_ROSE, dot: BRAND_ROSE),
        hero(style: "editorial"),
        figures_section(style: "editorial"),
        comparison_section(colour: "#5f5960", accent: "#a92f58"),
        sports_section(style: "editorial"),
        months_section(style: "editorial"),
        footer(colour: "#5f5960", brand: "#24202a", accent: "#a92f58")
      ].join
    end

    def pop_content
      [
        header(colour: "#202c51", muted: "#202c51", mark: "#202c51", dot: BRAND_ROSE_DEEP, on_dark: true),
        hero(style: "pop"),
        figures_section(style: "pop"),
        comparison_section(colour: "#ffffff", accent: "#ffd86b", dark: true),
        sports_section(style: "pop"),
        months_section(style: "pop"),
        footer(colour: "#ffffff", brand: "#ffd86b", accent: "#ffd86b", panel: "#202c51")
      ].join
    end

    def header(colour:, muted:, mark:, dot:, on_dark: false)
      s = section(:header)
      mark_size = story? ? 52 : 40
      y = s.y + (s.height - mark_size) / 2
      # "pop" keeps the name on the navy side of its diagonal.
      account_width = on_dark ? 290 : [ content_width * 0.42, 360 ].min
      account_tag = if blank?(@content.account_name)
        ""
      else
        fit = text_fit(@content.account_name, max_width: account_width, max_size: story? ? 26 : 21,
          min_size: story? ? 19 : 16)
        text_tag(fit, x: right, y: s.y + s.height / 2 + fit.size * 0.36,
          fill: on_dark ? "#ffd86b" : muted, anchor: "end")
      end
      <<~SVG.delete("\n")
        #{brand_mark(@margin, y, mark_size, mark)}
        #{wordmark(x: @margin + mark_size + 14, centre: s.y + s.height / 2, ink: colour, dot:)}
        #{account_tag}
      SVG
    end

    # DESIGN.md §5.2: "allure" in the style's ink and a rose full stop.
    def wordmark(x:, centre:, ink:, dot:)
      size = story? ? 42 : 34
      %(<text x="#{n(x)}" y="#{n(centre + size * 0.32)}" fill="#{ink}" font-family="#{font_family}" font-size="#{size}" font-weight="700" letter-spacing="#{n(size * TRACKING[:wordmark])}">allure<tspan fill="#{dot}">.</tspan></text>)
    end

    def hero(style:)
      s = section(:hero)
      panel = if style == "pop"
        top = s.y - (story? ? 16 : 8)
        bottom = s.y + s.height + (story? ? 8 : 4)
        %(<path d="M0 #{n(top)} H#{@width} V#{n(bottom - 34)} L#{@width - 34} #{n(bottom)} H0 Z" fill="#202c51"/>)
      else
        ""
      end
      colours = case style
      when "aurora"
        { main: "#ffffff", shadow: "#c5426c", outline: "#f7a8bd", headline: "#ffffff", subtitle: "#f7a8bd", align: "middle" }
      when "editorial"
        { main: "#24202a", shadow: "#c5426c", outline: "#a92f58", headline: "#24202a", subtitle: "#a92f58", align: "start" }
      else
        { main: "#ffd86b", shadow: "#c5426c", outline: "#fff3c4", headline: "#ffffff", subtitle: "#ffd86b", align: "start" }
      end
      year = year_fit
      year_baseline = s.y + (story? ? 10 : 9) + year.size * CAP_HEIGHT
      headline_width = content_width - (story? ? 64 : 48)
      headline = text_paragraph(@content.headline, max_width: headline_width,
        max_size: story? ? 42 : 28, min_size: story? ? 24 : 17, max_lines: 2, tracking: TRACKING[:headline])
      # The shadow ends 10 px below the year baseline. These offsets leave
      # at least 28 px (story) or 18 px (square) before the headline's ink.
      headline_y = year_baseline + (story? ? 74 : 50)
      last_headline_y = if headline.any?
        headline_y + (headline.length - 1) * headline.first.size * 1.15
      else
        year_baseline
      end
      subtitle_y = last_headline_y + (story? ? 46 : 38)
      x = colours[:align] == "middle" ? @width / 2 : @margin
      anchor = colours[:align] == "middle" ? "middle" : "start"
      tags = [ panel, year_layers(year, year_baseline, colours) ]
      headline.each_with_index do |line_fit, index|
        tags << text_tag(line_fit, x:, y: headline_y + index * line_fit.size * 1.15,
          fill: colours[:headline], anchor:)
      end
      unless blank?(@content.subtitle)
        subtitle = text_fit(@content.subtitle, max_width: headline_width,
          max_size: story? ? 28 : 20, min_size: 14)
        tags << text_tag(subtitle, x:, y: subtitle_y, fill: colours[:subtitle], anchor:)
      end
      tags.join
    end

    def year_fit
      text_fit(@content.year, max_width: story? ? 1016 : 1000,
        max_size: story? ? 400 : 390, min_size: story? ? 330 : 300, tracking: TRACKING[:year])
    end

    def year_layers(year, baseline, colours)
      centre = @width / 2
      [
        text_tag(year, x: centre, y: baseline + 10, fill: colours[:shadow], anchor: "middle", opacity: 0.48),
        text_tag(year, x: centre, y: baseline, fill: "none", anchor: "middle",
          stroke: colours[:outline], stroke_width: 3, opacity: 0.82),
        text_tag(year, x: centre, y: baseline, fill: colours[:main], anchor: "middle")
      ].join
    end

    def figures_section(style:)
      return "" if @content.figures.empty?

      send("#{style}_figures", section(:figures))
    end

    def aurora_figures(s)
      layout = figure_layout(s)
      hero = layout[:hero]
      tags = [
        %(<rect x="#{n(hero[:x])}" y="#{n(hero[:y])}" width="#{n(hero[:w])}" height="#{n(hero[:h])}" rx="28" fill="url(#yr-card)" stroke="#f7d7e0" stroke-opacity=".26" stroke-width="2"/>),
        %(<rect x="#{n(hero[:x] + 32)}" y="#{n(hero[:y])}" width="#{n(hero[:w] - 64)}" height="5" rx="2.5" fill="url(#yr-rose)"/>),
        figure_text(@content.figures.first, hero, layout[:hero_value], value_colour: "#ffffff", label_colour: "#f7d7e0",
          max_label: story? ? 28 : 20, gap: story? ? 10 : 8, pad: story? ? 32 : 24)
      ]
      layout[:row].zip(@content.figures.drop(1)).each do |box, figure|
        tags << %(<rect x="#{n(box[:x])}" y="#{n(box[:y])}" width="#{n(box[:w])}" height="#{n(box[:h])}" rx="18" fill="#ffffff" opacity=".065" stroke="#f7d7e0" stroke-opacity=".18" stroke-width="2"/>)
        tags << compact_figure_text(figure, box, layout, value_colour: "#ffffff", label_colour: "#f7d7e0")
      end
      tags.join
    end

    def editorial_figures(s)
      layout = figure_layout(s)
      hero = layout[:hero]
      tags = [
        %(<rect x="#{n(hero[:x])}" y="#{n(hero[:y])}" width="8" height="#{n(hero[:h])}" fill="#c5426c"/>),
        line(hero[:x], hero[:y] + hero[:h], hero[:x] + hero[:w], hero[:y] + hero[:h], "#24202a", 2),
        figure_text(@content.figures.first, hero, layout[:hero_value], value_colour: "#a92f58", label_colour: "#5f5960",
          max_label: story? ? 28 : 20, gap: story? ? 10 : 8, pad: story? ? 32 : 24)
      ]
      layout[:row].zip(@content.figures.drop(1)).each do |box, figure|
        tags << line(box[:x], box[:y], box[:x] + box[:w], box[:y], "#24202a", 2)
        tags << compact_figure_text(figure, box, layout, value_colour: "#24202a", label_colour: "#5f5960")
      end
      tags.join
    end

    def pop_figures(s)
      layout = figure_layout(s)
      hero = layout[:hero]
      tags = [
        cut_rect(hero, fill: "url(#yr-night)", cut: story? ? 26 : 18),
        %(<path d="M#{n(hero[:x] + hero[:w] - 150)} #{n(hero[:y] + hero[:h])} L#{n(hero[:x] + hero[:w])} #{n(hero[:y] + hero[:h] - 70)} V#{n(hero[:y] + hero[:h])} Z" fill="#c5426c"/>),
        figure_text(@content.figures.first, hero, layout[:hero_value], value_colour: "#ffd86b", label_colour: "#ffffff",
          max_label: story? ? 28 : 20, gap: story? ? 10 : 8, pad: story? ? 32 : 24)
      ]
      layout[:row].zip(@content.figures.drop(1)).each do |box, figure|
        tags << cut_rect(box, fill: "#202c51", cut: story? ? 18 : 12)
        tags << compact_figure_text(figure, box, layout, value_colour: "#ffd86b", label_colour: "#ffffff")
      end
      tags.join
    end

    def figure_layout(s)
      pad = story? ? 32 : 24
      gap = story? ? 20 : 16
      row_gap = story? ? 18 : 14
      remaining = @content.figures.drop(1)
      hero_height = remaining.any? ? (story? ? 204 : 138) : s.height
      hero = { x: @margin.to_f, y: s.y, w: content_width.to_f, h: hero_height.to_f }
      maximum = remaining.any? ? (story? ? 122 : 82) : (story? ? 180 : 130)
      hero_value = text_fit(@content.figures.first.value, max_width: hero[:w] - 2 * pad,
        max_size: maximum, min_size: 32, tracking: TRACKING[:figure])
      other_cap = [ story? ? 44 : 36, hero_value.size / 2.0 ].min
      row_y = s.y + hero_height + row_gap
      row_height = s.y + s.height - row_y
      count = remaining.length
      row = Array.new(count) do |index|
        width = (content_width - gap * (count - 1)) / count.to_f
        { x: @margin + index * (width + gap), y: row_y, w: width, h: row_height }
      end
      { hero:, row:, hero_value:, other_cap: }
    end

    def compact_figure_text(figure, box, layout, value_colour:, label_colour:)
      cap = layout[:other_cap]
      pad = story? ? 26 : 22
      value = text_fit(figure.value, max_width: box[:w] - 2 * pad,
        max_size: cap, min_size: [ 12, cap ].min, tracking: TRACKING[:value])
      figure_text(figure, box, value, value_colour:, label_colour:,
        max_label: story? ? 20 : 17, gap: story? ? 5 : 3, pad:)
    end

    def figure_text(figure, box, value, value_colour:, label_colour:, max_label:, gap:, pad:)
      x = box[:x] + pad
      width = box[:w] - 2 * pad
      label = blank?(figure.label) ? nil : text_fit(figure.label, max_width: width, max_size: max_label, min_size: 12)
      # Ink, from the value's cap height to the label's baseline.
      label_drop = label ? value.size * 0.16 + gap + label.size * 0.78 : 0
      total = value.size * CAP_HEIGHT + label_drop
      value_y = box[:y] + (box[:h] - total) / 2 + value.size * CAP_HEIGHT
      tags = [ text_tag(value, x:, y: value_y, fill: value_colour) ]
      tags << text_tag(label, x:, y: value_y + label_drop, fill: label_colour) if label
      tags.join
    end

    def comparison_section(colour:, accent:, dark: false)
      return "" unless @sections.key?(:comparison)

      s = section(:comparison)
      text_width = content_width - (dark ? 64 : 48)
      lines = text_paragraph(@content.comparison, max_width: text_width,
        max_size: story? ? 23 : 20, min_size: 14, max_lines: 2)
      total = lines.sum { |line_fit| line_fit.size * 1.2 }
      y = s.y + (s.height - total) / 2
      tags = []
      if dark
        tags << %(<rect x="#{n(@margin - 12)}" y="#{n(s.y - 3)}" width="#{n(content_width + 24)}" height="#{n(s.height + 6)}" rx="10" fill="#202c51"/>)
      end
      tags << line(@margin + (dark ? 14 : 0), s.y + 7, @margin + (dark ? 14 : 0), s.y + s.height - 7, accent, 4)
      lines.each do |line_fit|
        y += line_fit.size * 0.78
        tags << text_tag(line_fit, x: @margin + (dark ? 32 : 22), y:, fill: colour)
        y += line_fit.size * 0.42
      end
      tags.join
    end

    def sports_section(style:)
      return "" unless @sections.key?(:sports)

      send("#{style}_sports", section(:sports))
    end

    def aurora_sports(s)
      sport_columns(s, label_colour: "#ffffff", share_colour: "#f7a8bd", bar_colour: "url(#yr-rose)",
        track_colour: "#ffffff", track_opacity: 0.14, pop: false)
    end

    def editorial_sports(s)
      sport_columns(s, label_colour: "#24202a", share_colour: "#a92f58", bar_colour: "#c5426c",
        track_colour: "#24202a", track_opacity: 0.12, pop: false)
    end

    def pop_sports(s)
      sport_columns(s, label_colour: "#ffffff", share_colour: "#ffd86b", bar_colour: "#c5426c",
        track_colour: "#ffffff", track_opacity: 0.20, pop: true)
    end

    def sport_columns(s, label_colour:, share_colour:, bar_colour:, track_colour:, track_opacity:, pop:)
      count = @content.sports.length
      gap = story? ? 20 : 16
      width = (content_width - gap * (count - 1)) / count.to_f
      pad = pop ? (story? ? 32 : 24) : 4
      @content.sports.each_with_index.map do |sport, index|
        x = @margin + index * (width + gap)
        inner_width = width - 2 * pad
        share = text_fit(sport.share_label, max_width: inner_width, max_size: story? ? 40 : 30, min_size: 16,
          tracking: TRACKING[:value])
        tags = []
        tags << cut_rect({ x:, y: s.y, w: width, h: s.height }, fill: "#202c51", cut: 16) if pop
        if pop
          tags << text_tag(share, x: x + pad, y: s.y + 62, fill: share_colour)
          label = text_fit(sport.label, max_width: inner_width, max_size: story? ? 22 : 17, min_size: 12)
          tags << text_tag(label, x: x + pad, y: s.y + 100, fill: label_colour)
        else
          labels = text_paragraph(sport.label, max_width: inner_width, max_size: story? ? 22 : 17,
            min_size: 12, max_lines: 2)
          label_y = s.y + 5
          labels.each do |line_fit|
            label_y += line_fit.size * 0.78
            tags << text_tag(line_fit, x: x + pad, y: label_y, fill: label_colour)
            label_y += line_fit.size * 0.32
          end
          tags << text_tag(share, x: x + pad, y: s.y + s.height - 30, fill: share_colour)
        end
        bar_y = s.y + s.height - 12
        tags << %(<rect x="#{n(x + pad)}" y="#{n(bar_y)}" width="#{n(inner_width)}" height="8" rx="4" fill="#{track_colour}" opacity="#{track_opacity}"/>)
        tags << %(<rect x="#{n(x + pad)}" y="#{n(bar_y)}" width="#{n(inner_width * sport.share)}" height="8" rx="4" fill="#{bar_colour}"/>)
        tags.join
      end.join
    end

    def months_section(style:)
      return "" unless @sections.key?(:months)

      send("#{style}_months", section(:months))
    end

    def aurora_months(s)
      month_skyline(s, bar_fill: "#f7a8bd", best_fill: "#f7a8bd", marker_fill: "#ffffff", bar_opacity: 0.48,
        ridge_fill: "url(#yr-rose)", ridge_opacity: 0.18, ridge_stroke: "#f7a8bd", baseline: "#f7d7e0", glow: true)
    end

    def editorial_months(s)
      month_skyline(s, bar_fill: "#24202a", best_fill: "#c5426c", marker_fill: "#c5426c", bar_opacity: 0.72,
        ridge_fill: "#c5426c", ridge_opacity: 0.09, ridge_stroke: "#24202a", baseline: "#24202a", glow: false)
    end

    def pop_months(s)
      pad = panel_pad
      panel = cut_rect({ x: @margin - 12, y: s.y - pad, w: content_width + 24, h: s.height + 2 * pad }, fill: "#202c51", cut: 18)
      panel + month_skyline(s, bar_fill: "#ffd86b", best_fill: "#f7a8bd", marker_fill: "#ffd86b", bar_opacity: 0.48,
        ridge_fill: "#c5426c", ridge_opacity: 0.22, ridge_stroke: "#ffd86b", baseline: "#ffd86b", glow: true)
    end

    def month_skyline(s, bar_fill:, best_fill:, marker_fill:, bar_opacity:, ridge_fill:, ridge_opacity:, ridge_stroke:, baseline:, glow:)
      gap = story? ? 12 : 8
      bar_width = (content_width - gap * 11) / 12.0
      base_y = s.y + s.height - 10
      max_height = s.height - 26
      best_index = @content.months.each_with_index.max_by { |ratio, index| [ ratio, -index ] }.last
      points = []
      bars = @content.months.each_with_index.map do |ratio, index|
        x = @margin + index * (bar_width + gap)
        height = max_height * ratio
        y = base_y - height
        points << [ x + bar_width / 2, y ]
        best = index == best_index
        %(<rect x="#{n(x)}" y="#{n(y)}" width="#{n(bar_width)}" height="#{n(height)}" rx="3" fill="#{best ? best_fill : bar_fill}" opacity="#{best ? 1 : bar_opacity}"/>)
      end
      point_path = points.map { |x, y| "#{n(x)} #{n(y)}" }.join(" L")
      area_path = "M#{n(points.first.first)} #{n(base_y)} L#{point_path} L#{n(points.last.first)} #{n(base_y)} Z"
      best_x, best_y = points[best_index]
      marker = marker_fill || best_fill
      artwork = [
        %(<path d="#{area_path}" fill="#{ridge_fill}" opacity="#{ridge_opacity}"/>),
        bars.join,
        %(<path d="M#{point_path}" fill="none" stroke="#{ridge_stroke}" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/>),
        line(@margin, base_y, right, base_y, baseline, 2),
        %(#{glow ? %(<circle cx="#{n(best_x)}" cy="#{n(best_y)}" r="18" fill="#{marker}" opacity=".18"/>) : ""}<circle cx="#{n(best_x)}" cy="#{n(best_y)}" r="7" fill="#{marker}" stroke="#{baseline}" stroke-width="3"/>)
      ]
      artwork.join
    end

    def footer(colour:, brand:, accent:, panel: nil)
      s = section(:footer)
      notice_width = content_width * (story? ? 0.56 : 0.54)
      brand_width = content_width * (story? ? 0.38 : 0.40)
      notice = text_paragraph(@content.notice, max_width: notice_width,
        max_size: story? ? 20 : 16, min_size: 12, max_lines: 2)
      brand_lines = if blank?(@content.brand_line)
        []
      else
        [ text_fit(@content.brand_line, max_width: brand_width, max_size: story? ? 19 : 15, min_size: 12) ]
      end
      tags = []
      if panel
        tags << %(<rect x="#{n(@margin - 16)}" y="#{n(s.y - panel_pad)}" width="#{n(content_width + 32)}" height="#{n(s.height + 2 * panel_pad)}" rx="12" fill="#{panel}"/>)
      end
      tags << line(@margin, s.y + 2, right, s.y + 2, accent, 2)
      tags << footer_lines(notice, s, x: @margin, colour:, anchor: "start")
      tags << footer_lines(brand_lines, s, x: right, colour: brand, anchor: "end")
      tags.join
    end

    def footer_lines(lines, s, x:, colour:, anchor:)
      total = lines.sum { |line_fit| line_fit.size * 1.2 }
      y = s.y + (s.height - total) / 2
      lines.map do |line_fit|
        y += line_fit.size * 0.78
        tag = text_tag(line_fit, x:, y:, fill: colour, anchor:)
        y += line_fit.size * 0.42
        tag
      end.join
    end

    def cut_rect(box, fill:, cut:)
      x, y, w, h = box.values_at(:x, :y, :w, :h)
      %(<path d="M#{n(x)} #{n(y)} H#{n(x + w)} V#{n(y + h - cut)} L#{n(x + w - cut)} #{n(y + h)} H#{n(x)} Z" fill="#{fill}"/>)
    end

    def font_family = @font_family ||= self.class.font_family

    def text_fit(value, max_width:, max_size:, min_size: 10, tracking: 0.0)
      Allure::Stats::YearReviewImage::Text.fit(value, max_width:, max_size:, min_size:, font: font_family, tracking:)
    end

    def text_paragraph(value, max_width:, max_size:, min_size: 10, max_lines: 2, tracking: 0.0)
      Allure::Stats::YearReviewImage::Text.paragraph(value, max_width:, max_size:, min_size:, max_lines:,
        font: font_family, tracking:)
    end

    def text_tag(fit, x:, y:, fill:, anchor: "start", opacity: nil, stroke: nil, stroke_width: 0)
      return "" if fit.text.empty?

      spacing = fit.tracking.zero? ? "" : %( letter-spacing="#{n(fit.size * fit.tracking)}")
      opacity_attribute = opacity.nil? ? "" : %( opacity="#{n(opacity)}")
      stroke_attribute = stroke ? %( stroke="#{stroke}" stroke-width="#{n(stroke_width)}" paint-order="stroke") : ""
      %(<text x="#{n(x)}" y="#{n(y)}" fill="#{fill}" font-family="#{font_family}" font-size="#{n(fit.size)}" font-weight="700" text-anchor="#{anchor}"#{spacing}#{opacity_attribute}#{stroke_attribute}>#{Allure::Stats::YearReviewImage::Text.escape(fit.text)}</text>)
    end

    def brand_mark(x, y, size, colour)
      scale = size / 776.0
      transform = "translate(#{n(x - (238 * scale))} #{n(y - (202 * scale))}) scale(#{n(scale)})"
      <<~SVG.delete("\n")
        <g transform="#{transform}" fill="#{colour}" fill-rule="evenodd">
          <path d="M 626 677 L 563 705 L 501 726 L 501 757 L 506 794 L 516 827 L 531 859 L 547 884 L 566 907 L 594 933 L 622 953 L 639 943 L 660 926 L 688 897 L 711 865 L 726 836 L 735 812 L 742 784 L 746 749 L 745 725 L 672 699 Z"/>
          <path d="M 515 264 L 488 272 L 464 282 L 414 310 L 363 351 L 334 382 L 312 412 L 306 410 L 288 410 L 274 414 L 256 426 L 243 446 L 239 464 L 241 482 L 250 501 L 264 515 L 253 559 L 249 592 L 249 640 L 251 659 L 261 708 L 283 764 L 296 738 L 280 689 L 272 637 L 273 586 L 277 558 L 285 526 L 287 524 L 307 524 L 320 520 L 330 514 L 346 496 L 353 478 L 353 456 L 345 436 L 334 422 L 357 392 L 381 367 L 416 338 L 456 313 L 501 294 Z M 290 433 L 303 433 L 317 439 L 326 449 L 331 463 L 330 475 L 323 489 L 314 497 L 298 502 L 285 500 L 276 495 L 267 485 L 262 471 L 263 458 L 269 446 L 281 436 Z"/>
          <path d="M 734 262 L 748 292 L 790 309 L 831 334 L 860 357 L 893 390 L 918 423 L 908 435 L 902 447 L 899 459 L 900 480 L 907 497 L 919 511 L 933 520 L 945 524 L 967 525 L 978 578 L 980 632 L 972 689 L 956 740 L 969 765 L 991 711 L 1002 662 L 1005 630 L 1004 586 L 997 542 L 989 515 L 1003 501 L 1012 483 L 1014 462 L 1010 446 L 1000 429 L 989 419 L 980 414 L 961 409 L 941 412 L 901 362 L 869 332 L 838 309 L 814 294 L 788 281 L 761 270 Z M 951 433 L 962 433 L 976 439 L 986 450 L 990 461 L 990 473 L 984 487 L 971 498 L 961 501 L 947 500 L 934 493 L 926 483 L 922 469 L 923 459 L 929 446 L 939 437 Z"/>
          <path d="M 586 225 L 576 232 L 558 253 L 271 835 L 239 905 L 238 928 L 244 943 L 257 957 L 279 965 L 343 965 L 363 958 L 375 947 L 519 645 L 603 475 L 615 463 L 626 461 L 635 465 L 647 482 L 761 719 L 856 930 L 866 948 L 880 960 L 899 966 L 970 966 L 986 961 L 999 951 L 1008 936 L 1010 928 L 1010 911 L 1007 900 L 801 479 L 697 255 L 689 243 L 676 230 L 667 224 L 650 217 L 621 214 L 605 217 Z"/>
        </g>
      SVG
    end

    def line(x1, y1, x2, y2, colour, width)
      %(<path d="M#{n(x1)} #{n(y1)} L#{n(x2)} #{n(y2)}" fill="none" stroke="#{colour}" stroke-width="#{n(width)}" stroke-linecap="round"/>)
    end

    def n(value) = format("%.3f", value.to_f).sub(/\.0+\z/, "").sub(/(\.\d*?)0+\z/, "\\1")
  end
end
