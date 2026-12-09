# frozen_string_literal: true

FactoryBot.define do
  factory :power_effort do
    workout
    user { workout.user }
    sport { workout.sport }
    duration_key { "min5" }
    duration_seconds { 300 }
    average_power { 250 }
    started_at { workout.started_at }
    start_offset_meters { 0.0 }
    end_offset_meters { 5_000.0 }
  end
end
