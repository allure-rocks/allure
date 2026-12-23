# Course catalogs

A course catalog is a collection of reference courses — segments, routes and
loops — that belongs to the instance rather than to a member. Once you enable
it, Allure recognizes its courses in every member's activities recorded in the
same place, and members find their efforts and a shared leaderboard in the
Segments section.

Catalogs are managed in the administration console at `/admin/catalogs`. They
need no environment variable.

## Practice place

Each catalog applies to one practice place: the real world, or one virtual
platform such as Zwift. A catalog's courses are only compared with activities
recorded there, so a real ride in London never matches a Zwift London course,
and the other way round. The practice place is chosen when the catalog is
created and cannot be changed afterwards.

## Local catalogs

Create a catalog, then import its courses from a file:

- **GPX** — each track (`<trk>`) or route (`<rte>`) becomes one course, named
  after its `<name>`; timestamps are not needed;
- **GeoJSON** — each `LineString` or `MultiLineString` becomes one course; the
  `name`, `kind` (`segment`, `route` or `loop`), `sport` (a sport slug) and `key`
  properties are read when present.

A file holds at most 5 MB, 200 courses and 20,000 points per course after
joining. Consecutive parts whose ends are at most 10 metres apart are joined in
order, with an identical junction point kept only once; a larger gap is still
refused. The import shows a preview first — each course new, updated, replaced
or unchanged, with its name, kind and sport editable — and writes nothing until
you confirm.

Re-importing a file is safe: a course is identified by its key, so an unchanged
course is left alone and a renamed one keeps its efforts. A course whose track
changed archives the previous one with its efforts and starts a new
leaderboard. Courses a file does not mention are never removed; remove a course
explicitly from the catalog page.

## Bundled catalogs

Allure ships two bundled catalogs, both installed disabled by `db:seed` when
the container starts, updated when a new Allure release ships new data, and
never downloaded at runtime. They cannot be edited; each can only be enabled or
disabled.

The **Zwift** catalog contains the published segments and routes of every Zwift
world, from the MIT-licensed
[zwift-data](https://github.com/andipaetzold/zwift-data) package, whose tracks
were collected from Strava segment streams.

The **MyWhoosh** catalog contains 98 courses — 47 routes and 51 segments —
across the five worlds calibrated against FIT rides or Strava segments, from
`mywhoosh-data` 0.2.0. It is matched only against MyWhoosh recordings. Its data
is not free and is redistributed by permission, with attribution
« © MyWhoosh ».

## Enabling and disabling

Enabling a catalog makes its courses visible to every member and looks for them
in the existing activities, in the background on the `default` queue.
Disabling it hides its courses from every list and stops matching new
activities; the efforts already recorded are kept and come back when you
enable it again. Deleting a local catalog deletes its courses and their
efforts.

## Privacy

A catalog course is not anyone's location history: it has no author and is
never federated. The efforts on it follow the ordinary leaderboard rules — an
athlete appears to others only through a publication that shares the route,
outside their privacy zones and unless they opted out of that course's board.
Every catalog action is recorded in the audit log.
