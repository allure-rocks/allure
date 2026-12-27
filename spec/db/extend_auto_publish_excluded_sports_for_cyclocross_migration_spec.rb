# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261227120000_extend_auto_publish_excluded_sports_for_cyclocross").to_s

RSpec.describe ExtendAutoPublishExcludedSportsForCyclocross do
  def migrate
    migration = described_class.new
    migration.suppress_messages { migration.migrate(:up) }
  end

  def profile_excluding(user, slugs)
    profile = create(:publishing_profile, user:)
    profile.update_columns(auto_publish_excluded_sports: slugs)
    profile
  end

  it "adds cyclocross to a profile that excludes cycling, sorted and unique" do
    profile = profile_excluding(create(:user), %w[walking cycling])

    migrate

    expect(profile.reload.auto_publish_excluded_sports).to eq(%w[cycling cyclocross walking])
  end

  it "also extends a profile that excludes its owner's default cycling sport" do
    user = create(:user, default_cycling_sport: catalog_sport("cycling_road"))
    profile = profile_excluding(user, %w[cycling_road])

    migrate

    expect(profile.reload.auto_publish_excluded_sports).to eq(%w[cycling_road cyclocross])
  end

  it "leaves every other profile alone" do
    user = create(:user, default_cycling_sport: catalog_sport("cycling_road"))
    unrelated = profile_excluding(user, %w[walking])
    another = profile_excluding(create(:user), %w[cycling_road])

    migrate

    expect(unrelated.reload.auto_publish_excluded_sports).to eq(%w[walking])
    expect(another.reload.auto_publish_excluded_sports).to eq(%w[cycling_road])
  end

  it "does not duplicate cyclocross and is safe to run twice" do
    already = profile_excluding(create(:user), %w[cycling cyclocross])
    cycling_only = profile_excluding(create(:user), %w[cycling])

    migrate
    migrate

    expect(already.reload.auto_publish_excluded_sports).to eq(%w[cycling cyclocross])
    expect(cycling_only.reload.auto_publish_excluded_sports).to eq(%w[cycling cyclocross])
  end
end
