# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §2.2, §4: a catalog course has no member owner, is
# public whatever its kind, is never distributed, and is readable while its
# catalog is enabled.
RSpec.describe Segment, "catalog courses" do
  it "accepts a catalog route, public with a board" do
    course = build(:catalog_course, kind: "route")

    expect(course).to be_valid
    expect(course).to be_ranked
    expect(course).not_to be_shareable
  end

  it "requires exactly one owner" do
    expect(build(:catalog_course, user: create(:user))).not_to be_valid
    expect(build(:segment, user: nil)).not_to be_valid
  end

  it "enforces the single owner, the catalog identity and the public visibility in the database" do
    course = create(:catalog_course)

    expect { course.update_column(:user_id, create(:user).id) }.to raise_error(ActiveRecord::StatementInvalid)
    expect { course.reload.update_column(:catalog_key, nil) }.to raise_error(ActiveRecord::StatementInvalid)
    expect { course.reload.update_column(:visibility, "private") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "keeps one live course per catalog key" do
    course = create(:catalog_course)

    expect { create(:catalog_course, catalog: course.catalog, catalog_key: course.catalog_key) }
      .to raise_error(ActiveRecord::RecordNotUnique)
    course.update!(active: false)
    expect(create(:catalog_course, catalog: course.catalog, catalog_key: course.catalog_key)).to be_persisted
  end

  it "is readable by every member while its catalog is enabled" do
    viewer = create(:user)
    course = create(:catalog_course)

    expect(described_class.readable_by(viewer)).to include(course)
    expect(course.viewable_by?(viewer)).to be(true)
    expect(course.viewable_by?(nil)).to be(false)

    course.catalog.update!(active: false)

    expect(described_class.readable_by(viewer)).not_to include(course)
    expect(course.reload.viewable_by?(viewer)).to be(false)
  end

  it "keeps a member's public segment readable beside the catalog courses" do
    viewer = create(:user)
    shared = create(:segment, visibility: "public")

    expect(described_class.readable_by(viewer)).to include(shared)
  end

  it "is owned by no member" do
    course = create(:catalog_course)

    expect(course.owned_by?(create(:user))).to be(false)
  end
end
