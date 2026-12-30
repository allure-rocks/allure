# Upgrading

## The usual procedure

```sh
git fetch --tags
git checkout <new-release-tag>
allure pull
allure up -d
```

Set `ALLURE_IMAGE` and `ALLURE_ROUTE_IMAGE_IMAGE` to the new tag in
`.env.production` before pulling. The published images are
`allurerocks/allure:<tag>` and `allurerocks/allure-route-image:<tag>`; to build
from source instead, run `allure build`.

Read the [changelog](https://github.com/allure-rocks/allure/blob/main/CHANGELOG.md)
first: a release that needs a step of its own says so below and there.

- The `rails` container applies pending migrations and reloads the reference
  catalogs (sports, equipment types) every time it starts. Workers restart on
  the new image.
- Derived data computed by an older version (analysis, route images, places…)
  is refreshed in the background; `/admin/jobs` shows what is outdated and
  offers the sweeps.
- Take a [backup](./backups) before upgrading.

To roll back, check out the previous tag and pull its images **only if the release
added no migration**; otherwise restore the backup taken before the upgrade.

## Automatic loop reconciliation

A one-off data migration schedules a fresh loop reconciliation on existing
positioned recordings, including recordings already processed by the previous
detector. It keeps loop identities until their efforts have been reassigned,
merges duplicate loops into the matching loop — the owner-renamed one when one
exists, otherwise the oldest — rebuilds detected laps and removes orphaned
loops. The kept loop retains its name and history. A loop the owner renamed
(`segments.renamed_at`, set by an explicit rename) is never removed by the
sweep; only the owner deletes it. Publications and original files do not
change.

The migration only invalidates detection markers and queues one sweep. The
worker processes recordings in batches of 100, at backlog priority behind new
imports. A fresh installation with no eligible recordings queues nothing.
Follow the pending count under **Administration → Jobs → Detected loops**.
There is normally no manual command to run. If the sweep fails, retry the job
there, or resume it with [`segments:loop_reuse`](../reference/cli).

The queue database must be available while the migration runs. If enqueueing
fails, startup fails visibly; restore queue connectivity and restart the web
container to retry the migration. Invalidation is retained, and rerunning the
migration or sweep is safe. Rolling back does not undo the derived-data
reconciliation or cancel jobs already queued.

## Automatic re-render of the Watopia and Paris route images

Zwift's October 2026 Watopia map adds the north-west archipelago its races start
on, and its July 2026 Paris map doubles the city. Both are new world images,
shipped with the application; a one-off data migration re-renders the owner
route images of the virtual activities drawn on those two worlds. Activities on
every other world keep their images: their artwork did not change, and the
renderer is the same.

The migration only invalidates those images and queues one sweep. The worker
processes them in batches of 100, at backlog priority behind new imports. A
fresh installation queues nothing. Follow the pending count under
**Administration → Jobs → Route images**. There is normally no manual command to
run; if the sweep fails, retry the job there, or resume it with
[`workouts:route_images`](../reference/cli). An activity that is published keeps
the image rendered at its publication: republish it to show the new map.

The queue database must be available while the migration runs. If enqueueing
fails, startup fails visibly; restart the web container to retry the migration.
Invalidation is retained, and rerunning the migration or sweep is safe.

## Automatic rebuild of the detected laps of teleport recordings

A virtual platform can move the athlete without moving them (a video route
returning to its start, a world change). The jump is not ground, so the smart
laps no longer count it as a climb: a one-off data migration rebuilds the
detected laps of every activity whose recording resumes 200 m or more from where
it stopped — a teleport, or a recording restarted elsewhere — and recomputes the
personal records, so the biggest-climb record no longer names a phantom climb.

The migration only enqueues one rebuild per affected activity; the worker
processes them in the background. A fresh installation queues nothing. Nothing
else changes: publications keep their snapshots, and an activity without a
teleport keeps the laps it had.

If enqueueing fails, startup fails visibly; restart the web container to retry
the migration. A rebuild is idempotent, so retrying it is safe.

## Release notes for operators

### After 0.11.3: update soon, and fetch the refused MyWhoosh rides

0.11.3 updates Nokogiri, the library that cleans the texts received from other
instances. A small crafted text could exhaust the memory of a server, so an
instance that federates should update without waiting. The release adds no
migration, and nothing needs to be run.

MyWhoosh rides whose original is a GPX used to be refused; they are now imported
like the FIT ones. The hourly sync only looks back one day, so it does not fetch
the earlier ones again: each member retrieves them from the connected service's
page, with **Retrieve activities** and a date range.

### After 0.11.2: cyclo-cross

Cyclo-cross is now a sport of its own: a watch or bike computer that records a
cyclo-cross ride imports it as **Cyclo-cross** instead of **Cycling**. The
sport arrives by itself at the first start, and the migration extends the
automatic publishing exclusions of every profile that excluded `cycling` or its
owner's default cycling sport, so those rides are not published by themselves.
Nothing needs to be run.

Rides imported earlier keep their sport until a rebuild. A rebuild is optional:
**Administration → Jobs → Workout rebuild** shows the pending count and queues
one sweep, a member rebuilds their own from **Settings → Data and rebuilds**,
and the whole instance in one command:

```sh
allure run --rm rails bin/rails workouts:rebuild
```

One run also covers the rebuild asked by 0.11.1. It moves a ride whose file is
detected as cyclo-cross — the FIT `cycling` / `cyclocross` pair, or a GPX type
or wording naming it — from **Cycling** (or the default cycling sport applied
at import) to **Cyclo-cross**, and re-applies the member's current default
cycling sport to a ride detected as plain cycling, so such a ride can change to
that current default too. It moves only a ride whose import entry still records
a detected sport: never a sport chosen by hand, declared by a Strava archive,
or taken from the import fallback. Publications keep the snapshot they were
made with.

### After 0.11.1: rebuild the workouts

0.11.1 corrects the maximum grade of climbs and descents. It also corrects the
distance, ascent and climbs of recordings whose altitude jumps around
impossibly, as some older watches wrote it. An activity imported before the
release keeps its old figures until it is analysed again:
**Administration → Jobs → Workout rebuild** shows the pending count and queues
one sweep, a member rebuilds their own from **Settings → Data and rebuilds**,
and the whole instance in one command:

```sh
allure run --rm rails bin/rails workouts:rebuild
```

The analysis version changed, so every activity that still has its original
file counts as outdated; an activity without one keeps its figures. The sweep
reads each file again, matches its segments and rebuilds its climbs, so there is
no need for `laps:backfill` on top. It runs in the background in batches of 100,
can be resumed with `AFTER_ID=`, and a fresh installation queues nothing.

An activity whose segment matching had failed on an impossible grade gets its
segments, climbs and intervals back. Its failed job stays listed on
`/admin/jobs` and can then be discarded.

Until the rebuild has run, the **Data quality** tab can flag the ordinary quirks
of a device again. Publications keep the snapshot they were made with.

### After 0.11.0: the guided setup and the MyWhoosh catalog

The migration adds `users.setup_prompted_at` without backfilling it, by design.
After the upgrade, each existing member is redirected once to the guided setup
on their next visit to a landing page. Demo shared accounts are excluded, and
there is nothing to run.

The bundled MyWhoosh catalog is installed disabled by `db:seed` at start. If
your members ride MyWhoosh, enable it from **Administration → Catalogs**;
existing activities are then matched in the background.

The name `setup` is reserved for new accounts, but an existing account that
already has it needs no action. Reserved-name validation applies only when an
account is created, and the username is immutable, so the account can still
save its other settings. Its profile remains `/@setup` and its actor
`/users/setup`, both distinct from the `/setup` wizard.

### After 0.10.6: the power curve of the existing recordings

0.10.6 gives every recording of a sport that measures power a power-duration
curve. The import computes it; a recording imported before the release carries
a version marker at zero, so it counts as outdated: **Administration → Jobs →
Power** shows the pending count and queues one sweep, a member rebuilds their
own from **Settings → Data and rebuilds**, and the whole instance in one
command:

```sh
allure run --rm rails bin/rails power_efforts:backfill
```

The backfill reads the stored points, never the original file, and recomputes
the records with no announcement, so no webhook fires. It is resumable, it
processes the recordings in batches of 100, and a fresh installation queues
nothing. Publications keep the snapshot they were made with: republishing an
activity adds the durations it holds.

### After 0.8.7: the storage volume moves to `/rails/storage`

Up to 0.8.7, `docker-compose.production.yml` mounted the `allure_storage`
volume at `/app/storage`, while the application writes to `/rails/storage`.
Uploaded originals, route images, photos, avatars, exports and received media
were therefore kept **inside each container** — not shared between `rails`,
`worker` and `route-image-worker`, and lost whenever a container was recreated.
The volume itself stayed empty.

The new Compose file mounts the volume at `/rails/storage`. Before you run
`allure up -d` with it, rescue the files the current containers hold:

1. **Stop** the stack — do not use `down`, which deletes the containers and
   their files:

   ```sh
   allure stop
   ```

2. Copy each application container's files out. They hold different files, and
   file names never collide, so merge them into one directory:

   ```sh
   mkdir -p storage-rescue
   for service in rails worker route-image-worker; do
     docker cp "allure-production-${service}-1:/rails/storage/." storage-rescue/
   done
   ```

3. Copy them into the volume, owned by the application user (uid 1000):

   ```sh
   docker run --rm \
     -v allure-production_allure_storage:/target \
     -v "$PWD/storage-rescue:/source:ro" \
     alpine sh -c 'cp -a /source/. /target/ && chown -R 1000:1000 /target'
   ```

4. Check out the new release, pull and start as usual. Then make sure the
   files are visible from every container:

   ```sh
   allure exec rails ls /rails/storage
   allure exec worker ls /rails/storage
   ```

5. Keep `storage-rescue` until you have checked a few activities, photos and
   route images, then delete it.

If containers were already recreated before this upgrade, the files they held
are gone. Route images can be rendered again (this re-renders every one):

```sh
allure run --rm rails bin/rails workouts:regenerate_route_images
allure run --rm rails bin/rails segments:regenerate_route_images
```

Lost originals and photos cannot be recovered by Allure; members can import
the files again.
