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
