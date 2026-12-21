# Bundled course catalogs

The catalogs Allure ships with ([CATALOGS.md](../../../docs/dev/CATALOGS.md)
§7). Each `*.json` document here is one catalog, installed by `db:seed`
(disabled until the operator enables it) and re-applied only when its
`data_version` changes. The application never downloads catalog data at
runtime.

## `zwift.json`

The published segments (sprints, climbs, laps) and routes of every Zwift
world.

- **Source.** The [`zwift-data`](https://github.com/andipaetzold/zwift-data)
  npm package by Andi Pätzold, version 2.2.1, MIT licence, pinned in
  `lib/tasks/catalogs.rake` by the SHA-256 of its tarball. That release carries
  the December 2026 data update and the missing Strava mappings of
  [PR #239](https://github.com/andipaetzold/zwift-data/pull/239).
- **Provenance of the tracks.** The package's streams (coordinates, cumulative
  distance and altitude) were collected from the Strava segment that
  corresponds to each Zwift route and segment, as its README states. Entries
  without a Strava mapping have no stream and are left out (`country-sprint`
  and `the-grade-sprint-rev`, below Strava's minimum segment length, and seven
  run routes), as are event-only routes.
- **Transformation.** Coordinates are turned from `[latitude, longitude]` into
  `[longitude, latitude]` and simplified with Douglas–Peucker at 2 m; altitude
  follows the kept points. Segments become `kind: segment`, routes
  `kind: route`; a route open to a single sport takes that virtual sport, the
  others every sport. Keys are `segments/<slug>` and `routes/<slug>`.
- **Credit.** `© Zwift · zwift-data`, shown on every course of the catalog.

Regenerate it in development with:

```sh
dip rails catalogs:zwift
```

To move to a new package version, update the version and the digest in the
task, run it, review the diff of course counts, and commit the result: the
next deploy archives the courses the release dropped and replaces the ones
whose track changed.

## `my_whoosh.json`

The published segments and routes of the calibrated MyWhoosh worlds.

- **Source.** The `mywhoosh-data` project, tag `v0.2.0`, especially
  `dist/mywhoosh.geojson` and `manifest.json`. The task pins release 0.2.0 and
  the GeoJSON SHA-256, and requires the manifest to carry the same version and
  digest.
- **Provenance of the tracks.** The pinned `mywhoosh-data` release carries
  MyWhoosh's own names, routes, segments and altitudes. Each world starts in
  its own image coordinates; the project places those tracks on the globe by
  calibration against Strava segments or recorded MyWhoosh FIT rides. Only
  worlds whose manifest method is `strava` or `fit` are included — currently
  Arabia, Belgium, Colombia, France and Switzerland. Provisional, manual and
  arbitrary placements are not reference geometry for Allure.
- **Transformation.** Coordinates already are `[longitude, latitude, altitude]`
  and keep that order. Douglas–Peucker simplification at 2 m selects the kept
  points; coordinates are rounded to six decimals and their altitudes to 0.1 m.
  Event-only routes and lines with fewer than two points are left out. Segments
  become `kind: segment`, routes `kind: route`; keys and names are kept
  verbatim, and only the two virtual sport slugs are retained.
- **Credit.** `© MyWhoosh`, shown on every course of the catalog.
- **Licence.** The data is proprietary to MyWhoosh and not free; it is
  redistributed in Allure under the agreement obtained by the `mywhoosh-data`
  maintainer. The catalog records `Proprietary, redistributed by permission`.

Copy the pinned manifest and GeoJSON from the local `mywhoosh-data` checkout
into Git-ignored `tmp/mywhoosh-data`, then regenerate in development with:

```sh
dip rails catalogs:mywhoosh MYWHOOSH_DATA=tmp/mywhoosh-data
```

A newly calibrated world arrives through a new `mywhoosh-data` release, not by
relaxing the method filter. Review that release, update the version and digest
pins in the task, regenerate, review the course-count and geometry diff, and
commit the JSON. The next deploy applies the new data version, archiving
removed courses and replacing changed tracks.
