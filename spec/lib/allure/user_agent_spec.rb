# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::UserAgent do
  {
    "Mozilla/5.0 (X11; Linux x86_64; rv:146.0) Gecko/20100101 Firefox/146.0" => "Firefox · Linux",
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:130.0) Gecko/20100101 Firefox/130.0" => "Firefox · Mac",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) " \
    "FxiOS/146.0 Mobile/15E148 Safari/605.1.15" => "Firefox · iPhone",
    "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 " \
    "Mobile Safari/537.36" => "Chrome · Android",
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/152.0.0.0 " \
    "Safari/537.36" => "Chrome · Linux",
    "Mozilla/5.0 (iPad; CPU OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) " \
    "CriOS/143.0.0.0 Mobile/15E148 Safari/604.1" => "Chrome · iPad",
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) " \
    "Version/27.2 Safari/605.1.15" => "Safari · Mac",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) " \
    "Version/26.0 Mobile/15E148 Safari/604.1" => "Safari · iPhone",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 " \
    "Safari/537.36 Edg/143.0.0.0" => "Edge · Windows",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 " \
    "Safari/537.36 OPR/125.0.0.0" => "Opera · Windows",
    "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/28.0 " \
    "Chrome/130.0.0.0 Mobile Safari/537.36" => "Samsung Internet · Android",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) " \
    "Allure iOS/0.0.4 Hotwire Native iOS; Turbo Native iOS; bridge-components: [topbar tabs]" => "Allure · iPhone",
    "Mozilla/5.0 (Linux; Android 16; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 " \
    "Mobile Safari/537.36 Hotwire Native Android; Turbo Native Android;" => "Allure · Android",
    "Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 " \
    "Safari/537.36" => "Chrome"
  }.each do |user_agent, label|
    it "reads #{label} from #{user_agent.truncate(60)}" do
      expect(described_class.label(user_agent)).to eq(label)
    end
  end

  it "names nothing it does not recognise" do
    [ "curl/8.9.1", "Alpha browser", "Mozilla/5.0 (X11; Linux x86_64)", "", nil ].each do |user_agent|
      expect(described_class.label(user_agent)).to be_nil
    end
  end
end
