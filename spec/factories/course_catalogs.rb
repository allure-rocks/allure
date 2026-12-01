# frozen_string_literal: true

FactoryBot.define do
  factory :course_catalog do
    sequence(:key) { |n| "club_#{n}" }
    name { "Cols du club" }
    source { "local" }
    platform { nil }
    active { true }

    trait :zwift do
      key { "zwift" }
      name { "Zwift" }
      source { "bundled" }
      platform { "zwift" }
      attribution { "© Zwift · zwift-data" }
      data_version { "1.0.0" }
    end
  end

  factory :catalog_course, parent: :segment do
    user { nil }
    catalog factory: :course_catalog
    sequence(:catalog_key) { |n| "course-#{n}" }
    catalog_digest { Digest::SHA256.hexdigest(catalog_key) }
    visibility { "public" }
    sport { nil }
  end
end
