# frozen_string_literal: true

require "rails_helper"

RSpec.describe CourseCatalog do
  it "accepts a local real-world catalog" do
    expect(build(:course_catalog)).to be_valid
  end

  it "refuses an unknown platform, source or key format" do
    expect(build(:course_catalog, platform: "nowhere")).not_to be_valid
    expect(build(:course_catalog, source: "remote")).not_to be_valid
    expect(build(:course_catalog, key: "Not A Key")).not_to be_valid
  end

  it "enforces the key format and source in the database" do
    catalog = create(:course_catalog)

    expect { catalog.update_column(:key, "Bad Key") }.to raise_error(ActiveRecord::StatementInvalid)
    expect { catalog.update_column(:source, "remote") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "names its practice place" do
    expect(build(:course_catalog).practice_place).to eq(Allure::Catalogs::PracticePlace::REAL)
    expect(build(:course_catalog, :zwift).practice_place).to eq("zwift")
  end

  it "deletes its courses with it" do
    course = create(:catalog_course)

    course.catalog.destroy!

    expect(Segment.exists?(course.id)).to be(false)
  end
end
