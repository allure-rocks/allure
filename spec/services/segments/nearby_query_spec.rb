# frozen_string_literal: true

require "rails_helper"

# The « around your places » query (docs/dev/SEGMENTS.md §7.1): readable
# active segments the viewer never traversed, within NEARBY_RADIUS_METERS of
# the start points of their recent positioned workouts, narrowed to the
# practiced sports, catalog courses facing only the anchors of their own
# practice place. The distance orders and is never selected, and a viewer
# without anchors falls back to the bbox the discover map's viewport names.
RSpec.describe Segments::NearbyQuery do
  let(:viewer) { create(:user) }
  let(:sport) { create(:sport) }
  let(:other_sport) { create(:sport) }
  let(:virtual_sport) { catalog_sport("cycling_virtual") }
  # The factories' own coordinates; ~9.3 km and ~5 km east of it below.
  let(:factory) { RGeo::Geographic.spherical_factory(srid: 4326) }
  let(:home) { factory.point(6.4074, 45.0710) }

  def nearby(viewer = self.viewer, bbox: nil)
    described_class.new(viewer:, bbox:).call
  end

  context "anchored by the viewer's recent workouts" do
    before { create(:workout, user: viewer, sport:, start_point: home) }

    it "keeps a segment within the radius and drops one beyond it" do
      create(:segment, user: viewer, sport:, name: "Côte proche")
      # ~11.5 km east, at this latitude: beyond the 10 km radius. The line
      # runs away from the anchor, so its nearest point is its start.
      away_point = factory.point(6.5534, 45.0710)
      create(:segment, user: viewer, sport:, name: "Col lointain",
                       geom: factory.line_string([ away_point, factory.point(6.5520, 45.0724) ]),
                       start_point: away_point,
                       end_point: factory.point(6.5520, 45.0724),
                       bounds: [ 45.0710, 6.5520, 45.0724, 6.5534 ])

      expect(nearby.map(&:name)).to eq([ "Côte proche" ])
    end

    it "keeps the all-sports courses and the anchor's sports only" do
      create(:segment, user: viewer, sport:, name: "Course du sport")
      create(:segment, user: viewer, sport: nil, name: "Course tous sports")
      create(:segment, user: viewer, sport: other_sport, name: "Course de l'autre sport")

      expect(nearby.map(&:name)).to contain_exactly("Course du sport", "Course tous sports")
    end

    it "drops a segment the viewer traversed and keeps the untouched one" do
      traversed = create(:segment, user: viewer, sport:, name: "Col déjà parcouru")
      untouched = create(:segment, user: viewer, sport:, name: "Col neuf")
      workout = create(:workout, user: viewer, sport:, start_point: home)
      create(:segment_effort, segment: traversed, workout:, user: viewer, sport:,
                              elapsed_time: 100, moving_time: 95)

      expect(nearby.map(&:name)).to eq([ "Col neuf" ])
    end

    it "orders by proximity without selecting any distance" do
      # ~5 km east and ~9 km west, each line running away from the anchor so
      # its nearest point is its start: the closer one leads, whatever the ids.
      east_point = factory.point(6.4708, 45.0710)
      west_point = factory.point(6.2933, 45.0710)
      create(:segment, user: viewer, sport:, name: "À 9 km",
                       geom: factory.line_string([ west_point, factory.point(6.2919, 45.0724) ]),
                       start_point: west_point,
                       end_point: factory.point(6.2919, 45.0724),
                       bounds: [ 45.0710, 6.2919, 45.0724, 6.2933 ])
      create(:segment, user: viewer, sport:, name: "À 5 km",
                       geom: factory.line_string([ east_point, factory.point(6.4722, 45.0724) ]),
                       start_point: east_point,
                       end_point: factory.point(6.4722, 45.0724),
                       bounds: [ 45.0710, 6.4708, 45.0724, 6.4722 ])

      rows = nearby
      expect(rows.map(&:name)).to eq([ "À 5 km", "À 9 km" ])
      # The proximity itself is never selected: only the row fields the list
      # renders.
      expect(rows.first.attributes.keys & [ "distance_to_viewer", "proximity" ]).to be_empty
    end

    it "carries the thumbnail geometry and the row sport of the list's rows" do
      create(:segment, user: viewer, sport:, name: "Côte proche")

      row = nearby.first
      expect(row.attributes["thumbnail_geojson"]).to start_with("{")
      expect(row.attributes["row_sport_id"]).to eq(sport.id)
    end

    it "keeps only the anchors' recent window" do
      stub_const("Segments::NearbyQuery::ANCHOR_WORKOUTS", 1)
      # The most recent workout is in another sport; the older one's sport is
      # no longer an anchor, so its segments stay out.
      create(:workout, user: viewer, sport: other_sport, start_point: home, started_at: 1.day.ago)
      create(:workout, user: viewer, sport:, start_point: home, started_at: 2.years.ago)
      create(:segment, user: viewer, sport:, name: "Côte proche")

      expect(nearby.map(&:name)).to be_empty
    end
  end

  context "catalog courses face their own practice place (docs/dev/CATALOGS.md §3)" do
    let(:zwift_catalog) { create(:course_catalog, :zwift) }
    let(:real_catalog) { create(:course_catalog, name: "Cols du club") }

    it "offers a real catalog course to real anchors and never to virtual ones" do
      create(:catalog_course, catalog: real_catalog, sport:, name: "Col du club")
      # A virtual ride: its practice place is the platform, not the real world.
      create(:workout, user: viewer, sport: virtual_sport, source: "Zwift", start_point: home)

      expect(nearby.map(&:name)).to be_empty
    end

    it "offers a virtual catalog course to the anchors of the same platform" do
      create(:catalog_course, catalog: zwift_catalog, sport: virtual_sport, name: "Watopia KOM")
      create(:workout, user: viewer, sport: virtual_sport, source: "Zwift", start_point: home)

      expect(nearby.map(&:name)).to eq([ "Watopia KOM" ])
    end
  end

  context "a viewer without any positioned workout" do
    it "falls back to the viewport the discover map names, most-run first" do
      create(:segment, user: viewer, sport:, name: "Dans la vue")
      create(:segment, user: viewer, sport:, name: "Hors de la vue",
                       geom: factory.line_string([ factory.point(2.35, 48.85), factory.point(2.36, 48.86) ]),
                       start_point: factory.point(2.35, 48.85),
                       end_point: factory.point(2.36, 48.86),
                       bounds: [ 48.85, 2.35, 48.86, 2.36 ])

      expect(nearby(bbox: [ 6.40, 45.06, 6.42, 45.08 ]).map(&:name)).to eq([ "Dans la vue" ])
      expect(nearby).to be_empty
    end
  end
end
