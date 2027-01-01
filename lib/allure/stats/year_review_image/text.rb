# frozen_string_literal: true

require "cgi"

module Allure
  module Stats
    module YearReviewImage
      # Text metrics for the two families the images are drawn in: the bundled
      # Inter Bold, and DejaVu Sans Bold when Inter cannot be used (Fonts).
      # librsvg ignores `textLength`, so these widths are the only thing that
      # keeps a line inside its box: they are the fonts' own advances (Widths),
      # and the safety factor in .width covers hinting and rounding.
      #
      # `tracking` is the SVG letter spacing as a fraction of the font size.
      module Text
        Fit = Data.define(:text, :size, :width, :constrained, :tracking)

        TABLES = { Fonts::INTER => Widths::INTER, Fonts::FALLBACK => Widths::DEJAVU }.freeze
        SAFETY = 1.03
        EPSILON = 0.01
        ELLIPSIS = "…"

        module_function

        # XML 1.0 rejects most C0/C1 controls even when they are escaped. Turn
        # them into whitespace before escaping, and scrub invalid UTF-8 so a
        # hostile string cannot make the SVG parser fail.
        def sanitize(value)
          string = value.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "").scrub("")
          string.gsub!(/[\u0000-\u0020\u007f-\u009f\u2028\u2029\ufdd0-\ufdef\ufffe\uffff]/, " ")
          string.gsub!(/\s+/, " ")
          string.strip
        end

        def escape(value)
          CGI.escapeHTML(sanitize(value))
        end

        def width(value, size, font: Fonts::INTER, tracking: 0.0)
          table = TABLES.fetch(font)
          graphemes = sanitize(value).unicode_normalize(:nfc).scan(/\X/)
          advances = graphemes.sum do |grapheme|
            grapheme.codepoints.sum { |codepoint| codepoint_width(codepoint, table) }
          end
          # Letter spacing sits between two characters and is not inflated by
          # the safety factor, which would overstate negative tracking.
          [ (advances * SAFETY) + (tracking * [ graphemes.length - 1, 0 ].max), 0.0 ].max * size.to_f
        end

        def fit(value, max_width:, max_size:, min_size: 10, font: Fonts::INTER, tracking: 0.0)
          text = sanitize(value)
          return Fit.new("", max_size.to_f, 0.0, false, tracking) if text.empty?

          max_width = max_width.to_f
          max_size = max_size.to_f
          min_size = [ min_size.to_f, max_size ].min
          unit_width = width(text, 1, font:, tracking:)
          size = [ max_size, max_width / unit_width ].min
          size = [ size, min_size ].max
          constrained = size < max_size
          fitted = text
          if width(fitted, size, font:, tracking:) > max_width + EPSILON
            fitted = truncate(fitted, max_width, size, font:, tracking:)
            constrained = true
          end
          Fit.new(fitted, size, width(fitted, size, font:, tracking:), constrained, tracking)
        end

        # Wrap at a common size, shrinking the whole paragraph before
        # truncating its last line. This keeps multiline German copy visually
        # coherent instead of giving every line a different font size.
        def paragraph(value, max_width:, max_size:, min_size: 10, max_lines: 2, font: Fonts::INTER, tracking: 0.0)
          text = sanitize(value)
          return [] if text.empty?

          max_size = max_size.to_f
          min_size = [ min_size.to_f, max_size ].min
          size = max_size
          lines = wrap_at(text, max_width.to_f, size, font:, tracking:)
          while lines.length > max_lines && size > min_size
            size = [ size - [ 1.0, size * 0.08 ].max, min_size ].max
            lines = wrap_at(text, max_width.to_f, size, font:, tracking:)
          end

          constrained = size < max_size
          if lines.length > max_lines
            lines = lines.first(max_lines)
            lines[-1] = truncate("#{lines[-1]} #{ELLIPSIS}", max_width.to_f, size, font:, tracking:)
            constrained = true
          end
          lines.map do |line|
            fitted = fit(line, max_width:, max_size: size, min_size: size, font:, tracking:)
            constrained ||= fitted.constrained
            Fit.new(fitted.text, size, width(fitted.text, size, font:, tracking:), constrained, tracking)
          end
        end

        def truncate(value, max_width, size, font: Fonts::INTER, tracking: 0.0)
          text = sanitize(value)
          return text if width(text, size, font:, tracking:) <= max_width + EPSILON

          graphemes = text.scan(/\X/)
          kept = []
          graphemes.each do |grapheme|
            candidate = (kept + [ grapheme, ELLIPSIS ]).join
            break if width(candidate, size, font:, tracking:) > max_width + EPSILON

            kept << grapheme
          end
          kept.empty? ? "" : "#{kept.join}#{ELLIPSIS}"
        end

        def wrap_at(text, max_width, size, font: Fonts::INTER, tracking: 0.0)
          words = sanitize(text).split(" ")
          lines = []
          current = +""
          words.each do |word|
            candidate = current.empty? ? word : "#{current} #{word}"
            if width(candidate, size, font:, tracking:) <= max_width + EPSILON
              current = candidate
              next
            end

            lines << current unless current.empty?
            current = +""
            if width(word, size, font:, tracking:) <= max_width + EPSILON
              current = word
            else
              # An unbroken URL or a 200-character display name is allowed to
              # be shortened; it must never widen the canvas.
              lines << truncate(word, max_width, size, font:, tracking:)
            end
          end
          lines << current unless current.empty?
          lines
        end

        # A character Inter lacks is drawn by the fallback family. The rest
        # (emoji, CJK, other scripts) is estimated generously.
        def codepoint_width(codepoint, table)
          table[codepoint] || Widths::DEJAVU[codepoint] || estimated_width(codepoint)
        end
        private_class_method :codepoint_width

        def estimated_width(codepoint)
          return 1.20 if codepoint.between?(0x1f000, 0x1faff)
          return 1.10 if wide_codepoint?(codepoint)

          1.0
        end
        private_class_method :estimated_width

        def wide_codepoint?(codepoint)
          codepoint.between?(0x2e80, 0xa4cf) || codepoint.between?(0xac00, 0xd7af) ||
            codepoint.between?(0xf900, 0xfaff) || codepoint.between?(0xff00, 0xff60) ||
            codepoint.between?(0xffe0, 0xffe6)
        end
        private_class_method :wide_codepoint?
      end
    end
  end
end
