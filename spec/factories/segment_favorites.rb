# frozen_string_literal: true

FactoryBot.define do
  factory :segment_favorite do
    user
    segment
    created_at { Time.current }
  end
end
