# frozen_string_literal: true

# Cyclo-cross becomes a sport of its own (docs/dev/AUTO-PUBLISHING.md §2). A
# profile that excluded `cycling` or its owner's default cycling sport did so
# because the member never wanted those rides published by themselves; a
# cyclo-cross ride used to be detected as that sport, so the list gains
# `cyclocross` too, sorted and deduplicated as the model stores it. Other
# profiles are untouched.
class ExtendAutoPublishExcludedSportsForCyclocross < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE publishing_profiles AS profiles
      SET auto_publish_excluded_sports = (
        SELECT array_agg(DISTINCT excluded.slug ORDER BY excluded.slug)
        FROM unnest(profiles.auto_publish_excluded_sports || ARRAY['cyclocross']) AS excluded(slug)
      )
      FROM users
      LEFT JOIN sports AS default_cycling_sports
        ON default_cycling_sports.id = users.default_cycling_sport_id
      WHERE profiles.user_id = users.id
        AND NOT ('cyclocross' = ANY(profiles.auto_publish_excluded_sports))
        AND (
          'cycling' = ANY(profiles.auto_publish_excluded_sports)
          OR default_cycling_sports.slug = ANY(profiles.auto_publish_excluded_sports)
        )
    SQL
  end

  def down
    # No inverse: a member may have added `cyclocross` to the list by hand
    # since, and a slug the previous version's catalog does not know is
    # harmless to it.
  end
end
