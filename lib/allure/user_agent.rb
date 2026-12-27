# frozen_string_literal: true

module Allure
  # The name a member recognises a signed-in device by (DESIGN.md §20.15):
  # « Firefox · Linux » rather than the raw user agent. Only the browser and
  # the system are read, never a version. An iPad asking for the desktop site
  # reads as a Mac, and a Chromium browser that does not name itself (Brave,
  # Vivaldi) reads as Chrome.
  module UserAgent
    # The companion app, which Hotwire Native marks as `hotwire_native_app?`
    # reads it.
    COMPANION = "Hotwire Native"
    COMPANION_NAME = "Allure"

    # In reading order: every Chromium browser also claims Chrome and Safari,
    # and Chrome claims Safari.
    BROWSERS = {
      "Edge" => %r{\b(?:Edg|EdgA|EdgiOS|Edge)/},
      "Opera" => %r{\b(?:OPR|OPiOS|OPT|Opera)/},
      "Samsung Internet" => %r{\bSamsungBrowser/},
      "Firefox" => %r{\b(?:Firefox|FxiOS)/},
      "Chrome" => %r{\b(?:Chrome|CriOS|Chromium|HeadlessChrome)/},
      "Safari" => %r{\bVersion/\S+.*\bSafari/}
    }.freeze

    # Android names Linux too, and an iPhone or iPad says « like Mac OS X ».
    SYSTEMS = {
      "iPhone" => /\biPhone\b/,
      "iPad" => /\biPad\b/,
      "Android" => /\bAndroid\b/,
      "Windows" => /\bWindows\b/,
      "Mac" => /\bMacintosh\b/,
      "Linux" => /\bLinux\b/
    }.freeze

    module_function

    # nil when neither the companion nor a known browser is recognised: the
    # caller then keeps the string as it is.
    def label(user_agent)
      string = user_agent.to_s
      name = string.include?(COMPANION) ? COMPANION_NAME : first_match(BROWSERS, string)
      return unless name

      [ name, first_match(SYSTEMS, string) ].compact.join(" · ")
    end

    def first_match(table, string)
      table.find { |_name, pattern| string.match?(pattern) }&.first
    end
    private_class_method :first_match
  end
end
