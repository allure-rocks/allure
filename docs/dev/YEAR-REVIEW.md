# Year review contract

The year review is an owner-only, full-screen story at `/me/year/:year`, with a
sanitized share image. This document binds the story, its figures and its
privacy boundary. **The data layer, owner-only route, server-rendered story,
animated browser player, sharing, the ways in and the facts of the screens
(§5.7) are implemented.**

## 1. Access and lifetime

- The route is owner-only. Another member, a signed-out visitor and a
  federated reader get no story and no data. It is never published, federated
  or exposed as a public link.
- A year with activities has a story. An empty year and a future year are 404.
  The current year is live and reads « so far »; later years are complete.
- Unpublished activities count exactly like published ones. Publication status
  never changes a figure.
- `Stats::YearReview` raises `ArgumentError` for a future year and the
  controller answers 404. It returns an empty value for an empty past or current
  year so the controller can apply the same rule.

**The ways in** (`Stats::YearReviewYears`, `DESIGN.md` §8.4 and §20.10), both on
the member's own calendar:

- `/me` shows one card from 1 December to 31 January, for December's own year
  and in January for the one just ended, when that year has an activity: one
  existence query, none the rest of the year;
- `/me/stats` lists every year with an activity, newest first, all year: one
  query. The current year reads « so far ».

## 2. The story — implemented

Nine screens appear in this order:

1. opening;
2. distance, with a real-world comparison;
3. elevation, with a real-world comparison;
4. time and regularity, with the 365-day grid (366 in a leap year);
5. sports podium;
6. month by month;
7. outing of the year, with an owner-only inline SVG track;
8. records;
9. final recap, with the **Share** button (§4).

A screen with no data is skipped. Skipping never changes the order of the
remaining screens. The sports podium describes the owner's own moving-time mix,
never a leaderboard or a comparison with another member. The outing screen is
skipped when there is no outing; a positionless outing draws no track and keeps
its figures static. Every available screen is server-rendered with its final,
localized figures. The track is projected and simplified in
`Allure::YearReview::Track` to at most 600 points, with one SVG path per
recording segment and no source coordinates in the output.

**The brand frames the story.** The data check, the opening and the recap are in
the Allure rose; the screens between have colours of their own. Wherever the
brand is written it is the real monogram and wordmark
(`shared/_brand_mark`, `shared/_brand_wordmark`) in their own colours on a
white surface, so the rose full stop reads on every background; the accessible
name is **Allure**, once. All text uses the application's font stack, weight 700
and the wordmark's -0.03em tracking for everything large.

**The opening's places.** The names in `@review.places` drift behind the title,
a handful at a time (about five on a phone, ten on a desktop), sized and faded
by their weight. They are decoration for the owner's eyes: hidden from
assistive technology, placed only in space the content leaves free, never
overlapping, a name too long for that space left out. With no places the screen
has no list. Places never leave this page: nothing shared carries them.

**The podium** stands second, first, third on screen and first, second, third in
the document, with one, two or three steps.

**The month curve** plots moving time (workouts when there is no time) as a
monotone cubic, so it never dips under zero or passes a value it does not have.
A live year stops at the current month. Its highest point carries its value, the
sentence under it describes that same month (moving time, workouts and
distance, the distance left out when there is none), and every month keeps a
text value. The curve's peak can differ from `busiest_month`, which counts
workouts and only decides whether the screen exists.

**The previous year** is compared on the distance, elevation and recap screens.
A change up to a doubling is a percentage. Above it, the story says how many
times the previous figure was multiplied (« 12 fois plus que… »). Against a
previous total under 10 km or 100 m of ascent, it gives that figure alone. No
previous figure, no line.

**Artwork** is decorative layered SVG (`Allure::YearReview::Scenery` and
`YearReviewScenesHelper`), drawn without any of the reader's data; the flag on
the summit carries no word.

Browsers use the dedicated `year_review` layout without the application chrome.
The iOS companion keeps the normal `application` layout, as guided setup does,
with its native bars (or the web topbar and bottom bar of an older companion),
or full screen without them (`DESIGN.md` §7.7, which names the two hooks the
app relies on). On this page alone the layout's padding is lifted, so the story
fills the web view edge to edge; its words and controls stay clear of the
safe-area insets and the tab bar, and the floating feedback button is hidden.
The close link returns to `/me`, and every story response carries
`Cache-Control: private, no-store`.

**Nothing under a control.** With the player on, each screen's words live in a
box between the progress bar and the controls (beside them on a short, wide
screen). A screen too tall for it scrolls inside that box; the calendar screen
tightens and drops its legend on phone web views. A phone's frame more than
twice as high as wide keeps what the crowded screens drop (`DESIGN.md`
§20.26).

## 3. Navigation and motion — implemented

- Autoplay gives each screen its own time (`SCREEN_DURATIONS`; the opening
  lasts 9 s, long enough for its place names).
- Tap, horizontal swipe and keyboard move backward and forward. A swipe (touch
  or pen) is at least 48 px and clearly sideways; vertical scrolling is left to
  the browser. Autoplay starts from the opening or data-check action, has one
  segmented SVG progress bar per available screen, and can be paused and
  resumed. Left/right arrows navigate, Space toggles play, and Escape follows
  the close link. Focus is never trapped; starting or navigating away from a
  focused link returns focus to the visible controls, and a Back or Next button
  that reaches an end hands focus to the other. Focusing a link or hiding the
  tab pauses playback. An open share sheet owns the keyboard and the pointer:
  `Escape` closes it, not the story.
- **Screen changes.** The screen left behind and its destination are both alive
  for 560–700 ms, moving only `transform` and `opacity` through the Web
  Animations API. Five changes form one family: a sideways push, a rise, a card
  coming forward, a disc of the destination's colour, and three colour bands.
  Going back plays the change that led forward, mirrored. There is never a
  queue: a new request first completes the running change, so at most two
  screens are ever visible. Autoplay time does not run during a change.
- **Prepared ahead.** Figures are fitted for every screen at connect and on a
  real change of size. Shortly after a screen lands, its neighbours are built in
  their starting state and painted invisibly (`.is-primed`, on top at an
  opacity of .001), so a change builds nothing. A screen's own animation starts
  when the change has landed; the screen being left keeps its picture until it
  is gone.
- Inactive screens are inert and hidden from assistive technology, including the
  one leaving. A polite live region names each new screen. Timers, animation
  frames, media-query and DOM listeners are released on disconnect and before
  Turbo caches the page; the cached markup returns to its readable server state.
- Paused, the story still changes screen on request, and shows the destination
  finished and still. Resuming plays it.
- `prefers-reduced-motion` produces a static version containing every figure
  and every word: screens change instantly, with no autoplay, drawing, count-up
  or drift; a few place names stand still and faint. The play control is
  disabled.
- Without JavaScript, controls that would be dead are hidden and every screen is
  readable in contract order. The month values are a plain list; the curve and
  the place names are not shown. The opening and data-check links are real
  fragment links, so they still move the reader through the story.
- Every screen carries `data-year-review-target="screen"` and
  `data-screen="<name>"`. The controller dispatches bubbling
  `year-review:enter`, `year-review:landed`, `year-review:leave`,
  `year-review:pause` and `year-review:resume` events on the screen element.
  Their detail contains `screen`, `index`, `reducedMotion` and `animated`;
  `animated` is false whenever reduced motion is requested or playback is
  paused. `enter` is the start of a change, `landed` its end.
- The only motion exception is scoped to this story: screen transitions,
  count-ups, confetti, drifting illustrations and drawn curves are allowed by
  `DESIGN.md` §16. No other Allure surface inherits them.
- Implementation uses CSS, SVG and DOM APIs. No new frontend dependency is
  allowed. The DOM-free rules live in `app/frontend/lib/year_review/`
  (`player.js`: state and gestures; `stage.js`: the change in flight;
  `transitions.js`: the keyframes; `curve.js`: the month curve; `places.js`:
  where the names go) and have a focused Node test.
- Safari rules that keep changes smooth: no SVG or CSS filters, no
  `backdrop-filter`, no large blurred shadows, and artwork in few, clipped
  layers.

## 4. Sharing — implemented

`Stats::YearReviewImage` draws the image from a `Content` value that
`Stats::YearReviewCard` builds. Sharing is a file the owner chooses to hand
over, not a publication and not a page other members can visit; there is no
public link.

### 4.1 The image

- PNG, story `1080×1920` or square `1080×1080`, in three styles: `aurora`,
  `editorial` and `pop`.
- **Totals only.** The year, a headline, « the year so far » for a live year
  (without a date), the owner's display name if wanted, up to four figures, the
  three sports with the most moving time and their shares (the story format
  only), the twelve months by moving time (by workouts for a year without any),
  the distance screen's sentence against the previous year, the notice that
  unpublished activities are counted, and « made with Allure ».
- The figures are distance, workouts, ascent and moving time, in the owner's
  units. A zero figure is left out; without distance the moving time leads,
  otherwise the workouts alone.
- Never a title, a precise date, a place, another person, a track, a piece of
  equipment, a highlight, a record or a fact. The card class reads only the
  review's year, totals, sports, months and previous distance, and its spec
  hands it a value holding nothing else.

### 4.2 The endpoint

```
GET /me/year/:year/image?format_name=story|square&style=aurora|editorial|pop&name=0|1&preview=1
```

- Owner only, with the story's 404 rules. There is no account identifier: it
  draws `current_user`'s year. An unknown value of `format_name`, `style` or
  `name` is 404; an absent one is `story`, `aurora`, with the name.
- `image/png`, `Cache-Control: private, no-store`, named
  `allure-<year>-<format>.png`: an attachment, or inline with `preview=1`.
- Drawn in the request (0.2 s or so), never stored, and limited to 60 requests a
  minute per account (429).

### 4.3 The share sheet

A modal of the recap (`DESIGN.md` §20.26) with the preview, the format, style
and name choices, the mandatory text (§19.42), then *Share* and *Download*.
Nothing is fetched until it opens.

- The preview is fetched as a `File` before any tap, because Safari only lets
  `navigator.share` run inside the gesture itself. A new choice aborts the
  previous request and a late answer is ignored
  (`app/frontend/lib/year_review/share.js`).
- *Share* needs `navigator.canShare({ files })`; without it the sheet offers
  the download alone. A cancelled share is not an error.
- The iOS companion hands the image's address to `bridge--download`, which
  fetches it with the session and opens the system share sheet. A companion
  without that component keeps the web share, or asks for an update.
- Without JavaScript the recap has a plain download link.

**Font.** The image is drawn in Inter Bold, bundled unmodified under
`lib/assets/fonts/inter/` (version, source and checksum in its `SOURCE.md`, SIL
OFL 1.1) and never served to browsers: the application's own pages keep the
system font (`DESIGN.md` §5.2), which a server has no copy of. It applies to
these images only.

- `Allure::Stats::YearReviewImage::Fonts` registers the file with Fontconfig for
  the process at boot. Nothing is installed or written, and other families
  resolve as before. Registration must precede any text drawing: Pango keeps a
  font map per thread and never re-reads it.
- If Inter cannot be registered or librsvg does not draw it, the image is drawn
  in DejaVu Sans Bold, laid out with that font's own widths.
- librsvg ignores `textLength`, so a line stays in its box only through the
  advance widths in `widths.rb`, generated from both fonts by
  `script/generate-year-review-font-widths`.
- The wordmark follows `DESIGN.md` §5.2 (lowercase, rose full stop, -0.03em).
  On the yellow of the `pop` style the full stop takes the darker rose.

## 5. Data layer — implemented

```ruby
Stats::YearReview.new(user:, year:, today:).call
```

`user` is the owner, `year` an Integer and `today` the owner-calendar Date.
The call is read-only and owner-scoped. It returns a frozen `Data` value with
frozen nested values and collections; Active Record objects held by the value
are not themselves frozen. All measures use SI units, with no
formatting, translated text or HTML.

### 5.1 Public value interface

| Root field | Type and meaning |
|---|---|
| `year` | Integer requested year |
| `in_progress` | Boolean; also `in_progress?` |
| `covered_range` | inclusive `Date..Date` contributing to the story |
| `empty` | Boolean, no workout in `covered_range`; also `empty?` |
| `totals` | `Totals` |
| `previous_year` | `PreviousYear`, including a zero total when there is no history |
| `months` | frozen Array of 12 `Month` rows |
| `busiest_month` | `Month` or nil |
| `days` | frozen Array of 365/366 `Day` rows for the whole calendar year |
| `active_day_count` | Integer days with at least one workout in `covered_range` |
| `longest_active_week_streak` | Integer consecutive active weeks |
| `best_week` | `Week` or nil |
| `favourite_weekday` | Integer `Date#wday` (0 Sunday, 1 Monday…) or nil |
| `sports` | frozen Array of `SportTotal`, ranked by moving time |
| `highlights` | `Highlights` |
| `records` | `Records` |
| `most_used_equipment` | `EquipmentTotal` or nil |
| `places` | frozen Array of at most 24 `Place`, most important first; empty when nothing is known (§5.6) |
| `distance_comparison` | `Allure::Stats::ReferenceComparisons::Comparison` |
| `elevation_comparison` | the same Comparison type |
| `suspicious_activities` | frozen Array of `SuspiciousActivity` |

Nested values are:

| Value | Fields |
|---|---|
| `Totals` | `workouts` Integer count; `distance` Float metres; `moving_time` Integer seconds; `ascent` Float metres |
| `Comparison` | `current`, `previous` Float in the metric's SI unit; `percent` Float or nil; `direction` `:up`, `:down`, `:flat` or `:none` |
| `Comparisons` | `workouts`, `distance`, `moving_time`, `ascent`, each a `Comparison` from `Allure::Stats::Trends.compare` |
| `PreviousYear` | `covered_range` inclusive Dates, `totals` Totals, `comparisons` Comparisons |
| `Month` | `month` Integer 1–12 plus the four Totals fields |
| `Day` | `date` Date plus the four Totals fields |
| `Week` | `start_date`, `end_date` Dates plus the four Totals fields |
| `SportTotal` | `sport` Sport, the four Totals fields, `moving_time_share` Float ratio 0–1 |
| `Highlights` | `longest_distance`, `biggest_ascent`, `longest_moving_time`, `outing_of_the_year`: Workout or nil |
| `Records` | `classic` Array of Record, `efforts` Array of EffortRecord, `power` Array of PowerRecord; each array is frozen and newest first |
| `EquipmentTotal` | `equipment` Equipment, `workouts` Integer count, `distance` Float counted metres |
| `SuspiciousActivity` | `workout` Workout, `reasons` frozen Array of stable Symbols |
| reference `Comparison` | `key` stable Symbol, `ratio` Float dimensionless, `reference_meters` Float metres |
| `Place` | `name` String as stored, `workouts` Integer count of the year's distinct workouts there, `weight` Float above 0 and at most 1, relative to the first place |

### 5.2 Calendars and totals

- `started_at` and record `workout_started_at` are naive UTC columns. Local
  midnight in `user.time_zone` becomes the inclusive lower SQL bound; the next
  local midnight is exclusive. Bucketing uses `Stats::Aggregates#period_node`.
- A live year covers 1 January through `today`; a complete year covers the
  whole year. `days` and `months` still cover the whole calendar, with future
  periods zero-filled. They never include a future-dated workout.
- The previous window is the same elapsed calendar period for a live year
  (`Allure::Stats::Periods`, including its 29 February clamp), otherwise the
  full previous year. All four comparisons use `Trends.compare`; zero previous
  value gives nil percent and `:none`.
- Distance and ascent use `Workout.counted_metric_node` inside
  `Stats::Aggregates`; an account excluding game-computed figures therefore
  excludes them here too. Workouts and moving time always count. Day, month,
  week, sport and previous-year figures derive from those same counted buckets.
  Year queries pass `limit: nil`, so `RECENT_LIMIT` never drops an activity.
- A busiest month has the most workouts, then moving time, then distance; ties
  choose the earlier month. It is nil in an empty year.

### 5.3 Regularity, sports and highlights

- Weeks start on `user.week_start`. A week crossing New Year keeps its real
  `start_date` and `end_date`, but only days inside `covered_range` contribute.
  The streak counts active week starts exactly seven days apart. Best week
  ranks counted distance, then moving time, then workouts, earliest first.
- Favourite weekday ranks workout count, then moving time; ties follow Monday
  through Sunday. Active days count distinct local dates, not workouts.
- Sports rank by moving time, then counted distance, workout count and catalog
  order. `moving_time_share` is that sport's moving time divided by all moving
  time, as a ratio rather than a percentage; it is 0 when total time is zero.
- Distance and ascent highlights use `counted_distance` and `counted_ascent`
  and require a positive counted value. Thus an excluded game distance cannot
  become the longest-distance highlight. Moving-time highlights require a
  positive value. Metric ties choose the earliest workout, then the lowest id.
- Outing of the year is the longest-moving-time workout among `positioned`
  workouts when any exists; otherwise it uses all workouts. This preference can
  make it different from `longest_moving_time`.
- Equipment ranks by counted distance, then workout count, then lowest id.
  Only equipment belonging to the owner is read. Game distance excluded from
  account totals adds zero here as well.

### 5.4 Records still standing

Classic `records`, `effort_records` and `power_records` are selected by the
owner and by `workout_started_at` inside `covered_range`. Classic rows also
pass `Record.visible_type?(record_type, sport)`, exactly as `MeController` does.
A surviving row may have a nil source workout after deletion.

Allure keeps the current winner, not a history of beaten records: recompute
re-points or removes the row. The review therefore answers « records still
standing today that were set in this year »; it cannot reconstruct a record
that was later beaten.

### 5.5 Reference comparisons

`Allure::Stats::ReferenceComparisons` is pure Ruby and returns keys and ratios,
never labels or sentences: `distance(metres, seed:)` over 32 references and
`elevation(metres, seed:)` over 22. Ratio is `value / reference_meters`.

**Selection.** The candidates are the references the total covers between 1 and
12 times, bounds included. Among them the highest SHA-256 of `seed:key` wins
(rendezvous hashing), and the service's seed is `account id:year`. Reloading a
story therefore never changes its references, while two accounts, or two years
of one account, usually get different ones. **In a live year the total grows,
so a reference can change as it grows**: only when the current one drops out of
the window or a reference entering it scores higher, never on every new metre.
Below the smallest reference, the smallest is used and told as a share; above
twelve times the largest, the largest is used. No reference is more than twelve
times the one before it, so no total falls in a gap.

**Sentences.** `YearReviewsHelper#year_review_reference_comparison` returns one
sentence in the reader's language, with no unit and no measure in it, so an
imperial reader meets no metric figure. A ratio under 0.85 is a percentage;
within 0.15 of a whole number it is « almost », exactly that number (within
0.025) or « just over » it; « twice » to « ten times » are words; otherwise it
has one decimal, and none from ten up. Each reference belongs to a kind
(`length`, `journey`, `river`, `marathon`, `lap`, `through`, `moon`,
`structure`, `summit`, `sky`) with its own patterns under
`year_review.references.patterns`, and has one `subjects` entry written in the
grammatical form its kind's patterns need in that language. A new reference
needs its row here, its subject in the five locales and, for a journey, its two
cities in the spec.

A journey is the great-circle distance between the two city centres, on a
sphere of radius 6,371,008.8 m, rounded to the kilometre, and every sentence
about one says « as the crow flies ». Lengths that sources give very
differently (the Nile, the Kiel Canal) or that change every year (long trails,
stage races) are left out.

| Key | Distance reference | Metres | Source or basis |
|---|---|---:|---|
| `:oresund_bridge` | Øresund Bridge | 7,845 | [Øresund Bridge](https://en.wikipedia.org/wiki/%C3%98resund_Bridge), bridge section |
| `:mont_blanc_tunnel` | Mont Blanc Tunnel | 11,611 | [operator](https://tunnelmb.net/en-US/a-comprehensive-safety-system) |
| `:confederation_bridge` | Confederation Bridge, Canada | 12,900 | [Confederation Bridge](https://en.wikipedia.org/wiki/Confederation_Bridge) |
| `:marathon` | marathon | 42,195 | the standard 42.195 km |
| `:channel_tunnel` | Channel Tunnel | 50,450 | [longest railway tunnels](https://en.wikipedia.org/wiki/List_of_longest_railway_tunnels) |
| `:seikan_tunnel` | Seikan Tunnel, Japan | 53,850 | same list |
| `:gotthard_base_tunnel` | Gotthard Base Tunnel | 57,100 | same list |
| `:suez_canal` | Suez Canal | 193,300 | [Suez Canal](https://en.wikipedia.org/wiki/Suez_Canal), Suez Canal Authority figure |
| `:london_paris` | London – Paris | 344,000 | great circle |
| `:rio_sao_paulo` | Rio de Janeiro – São Paulo | 361,000 | great circle |
| `:tokyo_osaka` | Tokyo – Osaka | 396,000 | great circle |
| `:nairobi_mombasa` | Nairobi – Mombasa | 440,000 | great circle |
| `:grand_canyon` | Grand Canyon length | 446,000 | [National Park Service](https://www.nps.gov/grca/faqs.htm), 277 river miles |
| `:london_edinburgh` | London – Edinburgh | 534,000 | great circle |
| `:sydney_melbourne` | Sydney – Melbourne | 713,000 | great circle |
| `:paris_berlin` | Paris – Berlin | 877,000 | great circle |
| `:santiago_buenos_aires` | Santiago – Buenos Aires | 1,139,000 | great circle |
| `:delhi_mumbai` | Delhi – Mumbai | 1,148,000 | great circle |
| `:rhine` | Rhine | 1,233,000 | Rhine Commission re-measurement ([Rhine](https://en.wikipedia.org/wiki/Rhine)) |
| `:great_barrier_reef` | Great Barrier Reef | 2,300,000 | [Great Barrier Reef](https://en.wikipedia.org/wiki/Great_Barrier_Reef), Marine Park Authority figure |
| `:murray` | Murray | 2,508,000 | [Geoscience Australia](https://www.ga.gov.au/scientific-topics/national-location-information/landforms/longest-rivers) |
| `:danube` | Danube | 2,850,000 | [Danube](https://en.wikipedia.org/wiki/Danube), the usual 2,850 km (the basin commission gives 2,857) |
| `:new_york_los_angeles` | New York – Los Angeles | 3,936,000 | great circle |
| `:london_new_york` | London – New York | 5,570,000 | great circle |
| `:yangtze` | Yangtze | 6,300,000 | [Britannica](https://www.britannica.com/science/worlds-longest-rivers-2225894) |
| `:cairo_cape_town` | Cairo – Cape Town | 7,239,000 | great circle |
| `:trans_siberian_railway` | Trans-Siberian Railway, Moscow – Vladivostok | 9,289,000 | [Britannica](https://www.britannica.com/topic/Trans-Siberian-Railroad) |
| `:moon_equator` | Moon’s equatorial circumference | 10,921,000 | [NASA Moon fact sheet](https://nssdc.gsfc.nasa.gov/planetary/factsheet/moonfact.html), equatorial radius |
| `:earth_diameter` | Earth’s equatorial diameter | 12,756,000 | [NASA](https://science.nasa.gov/earth/facts/) |
| `:london_sydney` | London – Sydney | 16,994,000 | great circle |
| `:earth_equatorial_circumference` | Earth’s equatorial circumference | 40,075,017 | WGS84 ellipsoid |
| `:earth_moon` | mean Earth–Moon distance | 384,400,000 | [NASA](https://science.nasa.gov/moon/facts/) |

| Key | Elevation reference | Metres | Source or basis |
|---|---|---:|---|
| `:arc_de_triomphe` | Arc de Triomphe | 49.5 | [Arc de Triomphe](https://en.wikipedia.org/wiki/Arc_de_Triomphe), 49.54 m |
| `:statue_of_liberty` | Statue of Liberty | 93 | [National Park Service](https://nps.gov/common/uploads/teachers/lessonplans/How%20Big%20is%20the%20Statue%20of%20Liberty%20(dimensions).pdf), ground to torch, pedestal included |
| `:big_ben` | Elizabeth Tower (Big Ben) | 96 | [Elizabeth Tower](https://en.wikipedia.org/wiki/Big_Ben), 96 m |
| `:great_pyramid` | Great Pyramid of Giza | 138.5 | [present height](https://en.wikipedia.org/wiki/Great_Pyramid_of_Giza) |
| `:washington_monument` | Washington Monument | 169 | [tallest structures](https://en.wikipedia.org/wiki/History_of_the_world%27s_tallest_structures), 555 ft |
| `:eiffel_tower` | Eiffel Tower | 330 | [Eiffel Tower](https://en.wikipedia.org/wiki/Eiffel_Tower), antennas included |
| `:empire_state_building` | Empire State Building | 381 | [tallest structures](https://en.wikipedia.org/wiki/History_of_the_world%27s_tallest_structures), roof, 1,250 ft |
| `:tokyo_skytree` | Tokyo Skytree | 634 | [Tokyo Skytree](https://en.wikipedia.org/wiki/Tokyo_Skytree) |
| `:burj_khalifa` | Burj Khalifa | 828 | [Burj Khalifa](https://en.wikipedia.org/wiki/Burj_Khalifa), architectural height |
| `:angel_falls` | Angel Falls (Salto Ángel) | 979 | [Angel Falls](https://en.wikipedia.org/wiki/Angel_Falls), total height |
| `:ben_nevis` | Ben Nevis | 1,345 | [Ben Nevis](https://en.wikipedia.org/wiki/Ben_Nevis), Ordnance Survey 2016 |
| `:kosciuszko` | Mount Kosciuszko | 2,228 | [mountains by elevation](https://en.wikipedia.org/wiki/List_of_mountains_by_elevation) |
| `:zugspitze` | Zugspitze | 2,962 | [mountains by elevation](https://en.wikipedia.org/wiki/List_of_mountains_by_elevation) |
| `:teide` | Teide | 3,715 | [mountains by elevation](https://en.wikipedia.org/wiki/List_of_mountains_by_elevation) |
| `:fuji` | Mount Fuji | 3,776 | [mountains by elevation](https://en.wikipedia.org/wiki/List_of_mountains_by_elevation) |
| `:matterhorn` | Matterhorn | 4,478 | [mountains by elevation](https://en.wikipedia.org/wiki/List_of_mountains_by_elevation) |
| `:kilimanjaro` | Kilimanjaro | 5,895 | [mountains by elevation](https://en.wikipedia.org/wiki/List_of_mountains_by_elevation) |
| `:denali` | Denali | 6,190 | [mountains by elevation](https://en.wikipedia.org/wiki/List_of_mountains_by_elevation), USGS 2015 |
| `:aconcagua` | Aconcagua | 6,961 | [Britannica](https://www.britannica.com/story/7-or-8-summits-the-worlds-highest-mountains-by-continent) |
| `:everest` | Everest | 8,849 | China–Nepal survey, 2020 |
| `:stratos_jump` | Felix Baumgartner’s 2012 jump | 38,969 | [FAI exit altitude](https://en.wikipedia.org/wiki/Red_Bull_Stratos) |
| `:karman_line` | edge of space, the Kármán line | 100,000 | FAI definition |

A mountain is its summit above sea level, and its sentences say the climb
starts from the sea.

### 5.6 Places of the year

`places` feeds the words behind the opening screen. It is read with one
owner-scoped query of the `workout_place_names` rows
([WORKOUT.md](WORKOUT.md)) of the workouts in `covered_range`, so the year's
bounds are the owner's time zone like every other figure.
`Allure::Stats::YearPlaces` ranks them:

- names differing only by case, spacing or Latin accents are one place, shown
  in its most frequent stored spelling (the accented one on a tie);
- a name with fewer than two letters or that is only a road number is skipped,
  and so is a place of kind `route`: a road is not a place;
- a virtual venue (`virtual_venue`) is skipped: a game's London is not a trip
  to London. A year spent only in virtual worlds has no places;
- the score is the square root of the number of distinct workouts there, plus 2
  for a remarkable place (`summit`, `pass`, `hut`, `viewpoint`, `waterfall`,
  `spring`, `cave`, `landmark`), plus 2 for a place on one of the year's five
  longest or five highest real-world outings (counted distance and ascent);
- places are ordered by score, then workout count, then name, and cut at 24.
  `weight` is the score divided by the first one.

Names are data: they are never translated, and a view always escapes them. They
are owner-only like the rest of the story and **never go to the shared image**,
a publication or a federated object.

### 5.7 Facts of the story

Beyond its totals, a year has facts a total hides. `Stats::YearHighlights`
gives each screen of the story at most one, as a sentence in the reader's
language (`insights.year.facts.*`), for every owner. No model takes part:

```ruby
Stats::YearHighlights.new(user:, year:, today:, review:, locale:).call
# => { screen => Allure::Insights::YearFact }
```

`Stats::YearFacts` collects the year, its past, its places, its segment passes
and its mutually confirmed companions in a constant number of queries, and
`Allure::Insights::YearFacts` (pure) turns them into facts. A fact appears only
past a conservative threshold, and never a decline, a health figure or a
repetition of what its screen already shows.

| Screen | Facts, best first | Rule |
|---|---|---|
| distance | first 10, 21.1 or 42.2 km run, 50, 100 or 200 km ride, 20 or 30 km walk; one outing's share of the year's distance; an unusual week | milestones need 5 outings of the family before the year and an account with 10 workouts over 180 days; share as below; week at least 50 km and 2.5 times a usual one |
| elevation | first 1,000, 2,000 or 3,000 m in one outing; one outing's share of the year's ascent | share: at least 1,000 m (or 100 km) in the year; 15 % from 10 outings, 40 % from 5 to 9 |
| time | a return after a pause; days in a row; a day far beyond the usual; more active days than the year before; three sports in one day | pause of 42 days after 5 workouts in 180 days, then 5 more; 5 days; 3 hours and 3 times a usual active day; +20 % against a well-covered previous year |
| sports | a sport taking over from July; a sport practised for the first time; another leading sport than the year before | halves of a complete year with 8 workouts each |
| months | the month longest in distance, only when it is not the month the screen names | 20 workouts, 100 km, 1.1 times the named month |
| outing | the most faithful companion; a summit, pass or landmark returned to | 3 outings |
| records | a progression at comparable effort; a segment's gain; a segment returned to | first against last third of comparable outings, 5 % faster (4 % with no higher heart rate, which is never written); 3 passes and 3 %; 5 outings |
| recap | the best fact left | |

A segment pass from a game-distance recording still counts as a return, but its
`elapsed_time` is nil, so it is never used for the segment's gain comparison.

No fact is told twice, the opening tells none, and a busiest day made only of
the outing of the year is left to its screen. The week streak, the distance and
ascent against the year before, the favourite weekday and the best week are
already on their screens and never repeated as facts.

The controller gives the views that hash as `@facts`, and each screen with a
fact renders `year_reviews/_note`: one escaped sentence (`DESIGN.md` §20.26 for
the layout). A day is written by `YearFacts.day_text`, for the facts and the
story alike: « 1er mars » in French. Facts are owner-only like the rest of the
story and never go to the shared image.

## 6. Ruby data check — implemented

The story flags suspicious activities **before** it starts. Ruby computes every
finding. The implemented step shows the count,
at most three linked workouts with plain-language reasons, and « start anyway »
as its main action. Its copy is calm and says that nothing has been changed or
removed. Nothing is corrected, deleted or excluded automatically, and a flagged
workout still contributes to every total and can still be a highlight. A false
alarm is worse than a miss.

`Allure::Stats::SuspiciousActivities` contains the pure rules. The service
passes only the owner's workouts and returns findings for workouts in the
reviewed year. Both members of a duplicate pair are marked when both are in
that year. Overlapping recordings across New Year are examined, but the
neighbour outside the year is not returned.

| Reason | Conservative rule |
|---|---|
| `:contested_metrics` | `contested_metrics` is non-empty |
| `:probable_duplicate` | Two recordings of one owner have the same `Allure::Together::SportFamilies` family; positive distances differ by at most 1,000 m **and** 2% of the larger distance; elapsed recording windows overlap by at least 1,800 s **and** 80% of the shorter elapsed duration |
| `:implausible_distance` | Stored distance exceeds the family ceiling below |
| `:implausible_average_speed` | Stored average speed, converted from m/s to km/h, exceeds the family ceiling below |

| Family | Distance ceiling | Average-speed ceiling |
|---|---:|---:|
| cycling, including halfbike | 5,000 km | 120 km/h |
| running and trail | 2,000 km | 36 km/h |
| walking, hiking, mountaineering, snowshoes | 500 km | 20 km/h |
| inline skating | 1,000 km | 70 km/h |
| pool and open-water swimming | 200 km | 15 km/h |
| rowing, kayaking, canoeing | 1,000 km | 30 km/h |
| stand-up paddleboarding | 1,000 km | 25 km/h |
| swimrun | 2,000 km | 36 km/h |
| tennis and padel | not checked | 36 km/h |

Virtual sports and families without a row are not checked for implausible
distance or speed: their model may differ and the cost of a false alarm is
high. They still receive the contested-metric and duplicate checks. Duplicate
comparison reuses the co-presence sport families, but does not require GPS
co-presence or exclude virtual recordings.

## 7. Story DOM hooks — implemented

The animation and sharing layers build on the server markup rather than
replacing it. Every name below is a `data-year-review-target` value unless
written otherwise.

- Screens: `screen`, with `data-screen="<name>"` and `data-duration` (the
  autoplay budget in milliseconds). The current screen has `.is-active`; during
  a change the one left behind has `.is-leaving`, and prepared neighbours
  `.is-primed`. `story` holds them (`.is-transitioning` during a change), `check`
  is the data check before them and `wipe` the colour swept between two screens.
- Facts: a screen with one has `.has-note` and a `.year-review__note` holding
  `.year-review__note-fact`, which the animation layer brings in after the
  figure. `.year-review__lede` wraps the title block where the note stands
  beside it, and `.year-review__recap-side` everything beside the recap card.
- Figures: `figure` with `data-figure`; `data-value` keeps the raw SI unit,
  ratio, count or record value while the element text already contains the
  final localized formatting.
- Artwork: a layer with `data-depth="<1..5>"` rises into place when its screen
  lands, the nearer the farther. `distanceRoad` (with `pathLength="1"`) and
  `distanceHead` draw the trail; `mountainFill` is the massif's layer and
  `summitFlag` the wordless flag on it.
- Opening: `places`, a list hidden from assistive technology, one item per name
  with `data-weight` (0 to 1). Absent when the year has no place.
- Regularity: each real calendar day is `day` with `data-day` and `data-level`;
  `data-future="true"` marks the uncovered tail of a live year. Padding cells
  have no day target.
- Sports: one `podiumItem` per step, in rank order, with `data-rank`; inside it
  `podiumStep`, and on the first step `podiumShine`.
- Months: each month is `month` with `data-month`, `data-value` (moving time in
  seconds, or the workout count for a year without any), `data-future` and
  `data-busiest`. The server renders no geometry: `screens/months.js` draws
  `curveLine`, `curveArea`, `curveReveal`, `curveHead` and `curvePeak` inside
  `curve` from those values.
- Outing: every recording segment is a separate `trackPath` SVG path with
  `data-track-segment` and `pathLength="1"`; `trackFinish`, `trackHalo` and
  `trackHead` are the moving and end marks. No path exists when geometry is
  absent.
- Records: `record` with `data-record-id` and `data-record-kind`,
  `recordTrophy`, and the `confetti` canvas.
- Player: one `progressSegment` per available screen, containing a
  `progressFill` rectangle whose SVG `transform="scale(<ratio> 1)"` is all the
  player changes; `controls`, `previous`, `next`, `play`, `playLabel`,
  `playIcon`, `announcement`, `close`, `start` and `enhancedOnly`.
- Sharing: the recap's `share` element holds the sheet's opener and
  `shareFallback`, the plain download link the player hides. The sheet is a
  `dialog` driven by `year-review-share`, whose `year-review-share:open` event
  makes the player hold still.
