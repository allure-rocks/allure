# frozen_string_literal: true

FactoryBot.define do
  factory :power_record do
    workout
    user { workout.user }
    sport { workout.sport }
    duration_key { "min5" }
    duration_seconds { 300 }
    average_power { 250 }
    workout_started_at { workout.started_at }
  end
end
