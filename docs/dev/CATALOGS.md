# Course catalogs contract

A course catalog is a named collection of reference courses — segments, routes
and loops — that belongs to the instance rather than to a member. The operator
creates or enables it; Allure matches its courses against the activities
recorded where the catalog applies; members find their efforts and the boards
in the Segments section. A climb list for a club, a kayak circuit and the
sprints of a virtual world are the same mechanism: Zwift and MyWhoosh are two
data sources.

`SEGMENTS.md` remains the reference for the courses themselves: matching,
efforts, personal bests, boards and their eligibility. This document fixes what
a catalog adds.

## 1. Vocabulary

- **Catalog** (*catalogue*) — a `course_catalogs` row: identity, source,
  attribution, practice place and an on/off switch.
- **Catalog course** — a `Segment` row owned by a catalog instead of a member.
- **Practice place** (*lieu de pratique*) — where a recording happened: the
  real world, or one virtual platform of `Allure::Virtual::Platforms`.
- **Local catalog** — created and filled by the operator from `/admin`.
- **Bundled catalog** — shipped with Allure as pinned data (§7).

## 2. Data model

### 2.1 `course_catalogs`

| Column | Meaning |
|---|---|
| `key` | stable identifier, unique, `[a-z0-9_]{1,40}`; never user-facing |
| `name` | display name, 1–120 |
| `description` | optional, ≤ 2 000 |
| `source` | `local` or `bundled` |
| `platform` | `NULL` for the real world, otherwise a platform key (`zwift`) |
| `attribution` | optional credit shown on every course of the catalog (≤ 200) |
| `license`, `source_url` | optional provenance (≤ 120, an `http(s)` URL) |
| `data_version` | the pinned data version of a bundled catalog; `NULL` for a local one |
| `active` | default `false`; only an active catalog is listed and matched |

Database checks mirror the value sets and lengths. A bundled catalog cannot be
deleted or edited from `/admin`, only switched on or off.

### 2.2 Columns on `segments`

| Column | Meaning |
|---|---|
| `catalog_id` | the owning catalog; `ON DELETE CASCADE` |
| `catalog_key` | the course's stable key inside its catalog (≤ 120) |
| `catalog_digest` | SHA-256 of the reference geometry, for idempotent updates |

Invariants, each a database check:

- exactly one owner: `(user_id IS NULL) <> (catalog_id IS NULL)`;
- `catalog_key` and `catalog_digest` are present exactly when `catalog_id` is;
- a catalog course is `visibility = 'public'`, whatever its kind.

A partial unique index `(catalog_id, catalog_key) WHERE active AND catalog_id
IS NOT NULL` keeps one live course per key; archived rows (§5) keep the key.

A catalog course has no source workout, no remote segment and no
`privacy_zone_acknowledged_at`: it is nobody's location history. It is never
federated (`Segment#shareable?` is false) and never edited or deleted by a
member.

## 3. Practice place

The practice place of an activity is derived, never stored:

- a non-virtual sport is the real world;
- a virtual sport is `Allure::Virtual::Platforms.for_creator(workout.source)`,
  the same recognition as `Workouts::VirtualVenueNamer`;
- a virtual activity whose platform is unknown has no practice place and
  matches no catalog.

`Allure::Catalogs::PracticePlace.for(virtual:, source:)` (and
`Workout#practice_place`) returns `"real"`, a platform key or `nil`. A catalog course is a candidate for an activity only when the two
practice places are equal. A real ride in London therefore never matches Zwift
London, and the reverse never happens either. Members' own courses keep their
current rules.

## 4. Matching and boards

- `Segments::CandidateQuery.for_workout` adds the active catalog courses of
  kind `segment`, and of kind `loop` for a recording, whose catalog is active
  and whose practice place matches.
- `Segments::CandidateQuery.for_route_workout` adds the catalog routes on the
  same condition: a catalog route is matched as a whole inside the recording
  like any route (`SEGMENTS.md` §4.4).
- `Segments::CandidateQuery.for_segment` keeps a catalog course to the
  activities of its practice place.
- Detected-loop reconciliation (`Segments::MatchWorkoutJob`) never releases the
  efforts of a catalog loop and never reuses one as a detected loop: catalog
  loops and detected loops stay apart.
- A credit row (`SHARED-ACTIVITIES.md`) matches catalog segments, never catalog
  routes or loops, like every other course.

Boards keep the `SEGMENTS.md` §5.2 rule unchanged: the athlete always reads
their own efforts; another member sees an effort only through a publication
that shares its route, outside the athlete's active privacy zones and unless
the athlete opted out of that course's board. This holds for catalog routes
and loops too: they are the only routes and loops with a shared board.

A catalog course is readable by every signed-in member while its catalog is
active (`Segment.readable_by`). A disabled catalog's courses answer 404, are
absent from every list, and are no longer matched; their efforts are kept.

## 5. Updates

Applying a catalog's data (a local import or a bundled release) is idempotent
and keyed on `catalog_key`:

| Event | Effect |
|---|---|
| same key, same digest | name and description are updated in place and the efforts kept; a new kind, sport or tolerance also drops the course's efforts and matches it again |
| same key, new digest | the live row is archived (`active: false`, efforts kept); a new row takes the key; the board opt-outs are copied to it |
| key absent from a bundled release | the live row is archived |
| new key | a new row |

A local import adds or updates courses; it never archives the courses a file
does not mention. A course is removed from a local catalog only explicitly.

Enabling a catalog, or applying data while it is active, enqueues
`Catalogs::BackfillJob`: it gathers the candidate activities of every changed
course once, deduplicated, and enqueues one `Segments::MatchWorkoutJob` per
activity.

## 6. Local catalogs (`/admin/catalogs`)

The file parser (`Allure::Courses::FileReader`) and measured-line builder
(`Courses::CourseAttributes`) are shared with a member's planned-route import
(`SEGMENTS.md` §4.4). `Catalogs::Apply` adds the catalog ownership, public
visibility, key and digest; those are not properties of the shared reader.

The operator creates a catalog (name, description, attribution, practice
place), imports files into it, edits a course's name, kind, sport or tolerance,
removes a course, switches the catalog on or off, and deletes it. Every
mutation is recorded through `Admin::Audit` (`catalog_created`,
`catalog_updated`, `catalog_enabled`, `catalog_disabled`, `catalog_deleted`,
`catalog_imported`, `catalog_course_updated`, `catalog_course_removed`), with
aggregate metadata only — no coordinates.

Import formats:

- **GPX** — each `<trk>` becomes one course, its `<name>` the course name;
  timestamps are not required;
- **GeoJSON** — each `LineString` or `MultiLineString` feature (or `Feature` of
  a `FeatureCollection`) becomes one course; `properties.name`, `properties.kind`
  (`segment`, `route`, `loop`), `properties.sport` (a sport slug) and
  `properties.key` are read when present.

Limits: 5 MB per file, 200 courses per file, 20 000 points per course after
joining, at least two points and a positive length. Consecutive parts whose
ends are at most 10 metres apart are joined in order, never reordered or
reversed, and an identical junction point is kept only once. A larger gap is
still refused as `multiple_parts`. The key of a course without one is derived
from its name.

An import is two steps: the file is parsed and a preview lists every course —
glyph, distance, ascent, name, kind, sport, whether it is new, updated or
unchanged — with editable name, kind and sport; nothing is written until the
operator confirms. The uploaded file is kept as an unattached blob between the
two steps and purged on confirmation.

## 7. Bundled catalogs

A bundled catalog is generated in development by a pinned task, committed under
`lib/allure/catalogs/`, and installed by `db:seed` in development and
production (the test database stays without them; specs build their own):
created when missing, its data applied when `data_version` changed, and left
disabled until the operator enables it. The application never downloads
catalog data at runtime.

**Zwift** (`key: zwift`, `platform: zwift`): generated by
`bin/rails catalogs:zwift` from the MIT-licensed `zwift-data` npm package,
pinned by version and SHA-256. Its metadata (names, worlds, sports, event-only
flags) and its streams (coordinates and altitude) are read; event-only routes
and entries without a stream are left out; coordinates are converted from
`[latitude, longitude]` to `[longitude, latitude]` and simplified. Segments
(sprints, climbs, laps) are `kind: segment`; routes are `kind: route`. The
provenance — the package, its licence, and the fact that its streams were
collected from Strava segment streams — is recorded in
`lib/allure/catalogs/README.md`. Attribution: `© Zwift · zwift-data`.

**MyWhoosh** (`key: my_whoosh`, `platform: my_whoosh`): generated by
`bin/rails catalogs:mywhoosh MYWHOOSH_DATA=…` from `mywhoosh-data` 0.2.0,
pinned by version and by the SHA-256 of `dist/mywhoosh.geojson`, which must
also match the manifest. Only worlds calibrated against Strava segments or FIT
rides (`method: strava` or `fit`) are included; event-only routes and lines
with fewer than two points are left out. Coordinates already use
`[longitude, latitude, altitude]` order: the generator keeps that order,
simplifies the line at 2 m and carries altitude on the kept points. The data is
not free and is redistributed by permission. Attribution: `© MyWhoosh`.

## 8. Derivations

- **Place name** — a catalog course of a virtual catalog is never geocoded; a
  real-world one follows `SEGMENTS.md` (one reverse lookup when configured).
- **Terrain elevation** — never for a virtual catalog; a real-world catalog
  course follows the public-course rule of `ELEVATION.md` (the instance's
  service alone suffices).
- **Route image** — rendered like every course. A virtual catalog's course is
  drawn on its world's map image (`VIRTUAL-PLATFORMS.md` §2), chosen by the
  catalog's platform rather than by a sport.

## 9. Surfaces

- `/segments`: a catalog badge on catalog rows (never « À moi »), and on
  Mes parcours an origin choice (every course, the viewer's own, or one
  catalog) in the filter drawer.
- `/segments/:id`: the catalog's name and attribution in the header, the
  catalog badge linking to the catalog's page, and a kind line that names what
  the course is (« Itinéraire du catalogue », not « Segment partagé »); no edit
  or delete action; the private copy (`SEGMENTS.md` §5.6) and the board opt-out
  stay.
- The workout's Segments tab lists catalog efforts with the same badge.
- REST, MCP and webhooks expose no new field in this version; a catalog course
  is read through the existing representations, without an owner.
- A catalog course is not part of any member's data: the account export,
  which lists the member's own courses, leaves it out.
- **The Catalogues tab.** The tab replaces the plain filter with one card per
  active catalog, grouped relevant → others (the others folded once some
  already concern the viewer, listed flat otherwise). A catalog is
  **relevant** to the viewer when any of these holds:
  - it is a virtual catalog and its `platform` is the practice place of one of
    the viewer's workouts;
  - it is a real-world catalog and one of its courses lies within
    `NEARBY_RADIUS_METERS` of one of the viewer's recent positioned-workout
    start points (`Segments::NearbyQuery`'s anchor set);
  - the viewer holds at least one effort on one of its courses.
  Relevance is derived on every read: there is nothing to follow, hide or
  remember, and no preference row exists. A course the viewer wants to keep
  under the hand is starred instead (`SEGMENTS.md` §7.1).
- **One catalog, one page.** A card counts a catalog's segments, routes and
  loops apart and carries one link, the catalog's name, to
  `GET /segments/catalogs/:key` (`SegmentsController#catalog`). The catalog is
  part of the address, so the sport filter, the sort and the back button never
  leave it, and a disabled or unknown catalog answers 404. The page replaces
  the section's tabs with the way back — « ← Catalogues », above the title —
  the catalog's name and its attribution, and offers no creation action.
- **One kind at a time.** The page lists one kind, picked by `?type=segment|
  route|loop`: segments lead, then routes, then loops, whichever the catalog
  holds first, and an unknown or absent kind reads as that default. A switch
  under the header names only the kinds the catalog holds, with their counts,
  and is absent while it holds one; it keeps the chosen kind across the sport
  filter and the sort, which a plain filter (« Effacer le filtre ») never
  clears. Only active courses are listed, so a version an import replaced never
  reappears. The former `?tab=catalogs&origin=<key>` address redirects to the
  page. A course of another kind in a mixed list (Mes parcours, Favoris)
  carries its kind as a badge.

## 10. Out of scope

- Promoting a member's segment into a catalog.
- A sport list narrower than « all sports » but wider than one sport.
- Federating catalogs or subscribing to another instance's catalog.
- Remembering a member's stance on a catalog: relevance is derived, and a
  course worth keeping is starred.
- New REST or MCP fields for catalogs.
- Naming the Zwift route on an activity; links to third-party guides.

## 11. Testing

- Model: the owner check, the visibility check, the exception to
  `only_segments_are_shareable`, `readable_by` for an active and a disabled
  catalog.
- Matching: practice place in both directions; a catalog route matched end to
  end; a catalog loop kept by the detected-loop reconciliation; no catalog
  route or loop on a credit row.
- Updates: idempotent re-import, archive on a new digest, copied opt-outs, a
  bundled release archiving a removed key.
- Backfill: one match job per activity for a whole catalog.
- Import: GPX and GeoJSON, every limit, preview without writes, confirmation.
- Requests: 404 for a disabled catalog's course, no edit or delete for a
  member, the admin panel's audit rows, 404 for a non-operator.
- Bundled data: axis order, pinned digest, unique keys, no empty geometry, and
  MyWhoosh's calibrated-world and event-only filters.
