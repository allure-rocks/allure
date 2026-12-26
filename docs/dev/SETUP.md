# Guided-setup contract

The guided setup (« Configuration guidée ») is a wizard at `/setup` that
configures the important settings of an account in one pass. It is offered
once to every account — new accounts and existing accounts at release — and
can be re-run at any time from the account menu and from the `/settings` hub.
`DESIGN.md` governs the visuals and the copy; this document is the binding
contract for the trigger, the URLs, the steps and the saving rules. In
browsers the wizard is a page drawn as a dialog (DESIGN.md §10.29); in the
iOS companion it keeps the normal layout (§7).

## 1. Intent and non-goals

The wizard edits existing account settings through their ordinary model
validations and creates privacy zones through the same model as
`/settings/privacy-zones`. It is a convenience over settings, not a second
settings path:

- **nothing federates.** The wizard never publishes, never creates a
  publication, never sends anything to another instance. It only edits
  account columns and creates privacy zones;
- **no "completed" or "skipped" state, no per-step progress stored.**
  Abandoning is just navigating away. The only marker is the one-time offer
  stamp (§2);
- **no new settings.** Every field the wizard edits already exists on a
  `/settings` sub-page. Labels and §19 panels are reused verbatim; where the
  settings hint is written for experts, the wizard substitutes its own short,
  plain-language help. Each step intro explains a concrete consequence for the
  member rather than describing the fields;
- **a Back link, not a stored history.** The dialog header links back to the
  previous available step (§5); browser/native back and the progress indicator
  still cover the rest.

## 2. Marker and trigger

### 2.1 The marker

`users.setup_prompted_at` (datetime, null). Null means the offer has never
been made. The migration does **not** backfill, so existing accounts are
offered the wizard after the release. Accounts created by the demo seed
runner are stamped at creation (`Allure::Demo` shared accounts are excluded
from the offer entirely, §2.2).

### 2.2 The offer

The offer is a one-time redirect to `/setup`, done only from "landing"
actions through a `GuidedSetupPrompt` concern:

| Controller | Action |
|---|---|
| `MeController` | `show` |
| `FeedsController` | `show` |
| `WorkoutsController` | `index` |
| `SegmentsController` | `index` |
| `PeopleController` | `index` |

The redirect happens only when **all** of these hold:

- the request is a top-level HTML GET — never a request carrying
  `Turbo-Frame`, `X-Sec-Purpose: prefetch` (Turbo hover prefetch) or
  `X-Requested-With` (XHR);
- `setup_prompted_at` is null;
- the account is not a demo shared account (`Allure::Demo.shared_account?`);
- the request is not during a development impersonation
  (`DevTools::Impersonation`).

The stamp is atomic: `UPDATE users SET setup_prompted_at = … WHERE id = …
AND setup_prompted_at IS NULL`. The redirect happens only if **this** request
set the stamp, so several tabs open at once produce exactly one redirect. The
flash is kept across the redirect.

While on `/setup`, the release-notes dialog does not auto-open; it opens on
the next page the account visits.

`setup` becomes a reserved username (`User::RESERVED_USERNAMES`).

## 3. URLs

One controller, `SetupController`:

| Route | Meaning |
|---|---|
| `GET /setup` | Welcome; also the re-run entry |
| `GET /setup?step=<key>` | One step; an unknown or unavailable step redirects to `/setup` |
| `PATCH /setup` | Saves the current step (the step key is submitted); goes to the next available step; on validation error re-renders the step (422) |
| `POST /setup/privacy-zones` | Creates a zone from the zone step and re-renders that step |

## 4. Steps

Steps run in this order. Availability is computed per account and per
instance; the progress indicator (§5) counts only the available steps,
welcome and done excluded.

### 4.1 Welcome (no key; `/setup`)

A short neutral welcome valid for new and existing accounts alike. The brand
mark (`shared/_brand_mark`) is drawn large above the greeting
(DESIGN.md §10.28). There is **no step list**. The welcome contains:

- the greeting (`setup.show.heading`) and a one-line promise
  (`setup.show.intro`);
- exactly three short bullets explaining Allure's model: activities stay
  private until the member publishes them; privacy zones hide private places
  in what they publish; everything stays editable in Settings
  (`setup.show.bullets.*`);
- the estimated duration « Environ 2 minutes » (`setup.show.duration`) and the
  sentence saying the guided setup stays available from the account menu
  (`setup.show.menu_hint`);
- « Plus tard » (secondary, back to `/me`) then « Commencer » (primary, to the
  first available step), right-aligned with the primary action at the far
  right on every platform (§5).

### 4.2 Preferences (`preferences`)

Language (locale), unit system, time zone, week start and theme use plain
fields and the existing labels from `/settings/appearance`, `/settings/units`
and `/settings/profile`. There is **no preview**. The step intro explains the
consequence of familiar units and correct times; any helper copy is short and
written for a newcomer rather than copied from an expert-oriented settings
hint.

- the **theme** field is hidden in the iOS companion, exactly like
  `/settings/appearance` (§7.7). Elsewhere it is a Tabler `form-selectgroup`
  with icon + text: `ti-sun` / « Clair » and `ti-moon` / « Sombre », reusing
  `settings.appearance.themes.*`. Selecting a theme applies it to the page
  immediately, like the topbar toggle, and persists it to the account at once
  through the ordinary appearance-settings update. « Automatique » is out of
  scope for this version;
- the **language** is also saved at once on change through the ordinary
  appearance-settings update. The step then reloads in the chosen language;
- the **time zone** has no automatic prefill. When the browser's time zone
  (`Intl.DateTimeFormat().resolvedOptions().timeZone`) is a valid identifier
  that differs from the saved one, a suggestion line « Fuseau détecté :
  %{zone} » appears with a « Utiliser ce fuseau » button that selects it.

The remaining preferences save through the step's ordinary
« Enregistrer et continuer » action.

### 4.3 Sports and leaderboards (`sports`)

Titled « Sports et classements ». Default variant for cycling, running and
walking, as `/settings/sports`, **without** `count_game_distance`, chosen as
simple selects. Each generic sport has one short didactic hint, rendered from
the single `setup.sports.hint` key with `%{sport}` interpolated: « Quand votre
montre indique seulement « Vélo », Allure utilisera ce choix. » The **leaderboard
category** (women / men / unspecified) reuses the `leaderboard_category` label,
hint and the §19.6 panel verbatim, moved here from the preferences step.

### 4.4 Enrichments (`enrichments`)

Terrain elevation, weather and assistant opt-ins, under the step emblem
`ti-wand`. One introductory sentence (`setup.enrichments.intro_note`) explains
that external services complete activities and that nothing is sent without
the member's consent. Availability is determined per feature:

| Feature | Condition |
|---|---|
| Terrain elevation | `Allure::Elevation::Config.configured?` |
| Weather | `Allure::Weather::Config.enabled?` |
| Assistant | `Allure::Assistant::Config.enabled?` |

When at least one feature is configured, the step shows **all three**. A
configured feature keeps its editable opt-in and its §19.18 / §19.31 / §19.40
text verbatim. An unconfigured feature is still visible but greyed and
disabled, with « Non disponible sur cette instance »
(`setup.enrichments.unavailable`), so the member learns that it exists. Only
its name and unavailable explanation are shown: no editable consent controls
and no consent panel for a feature the instance cannot provide.
The whole step is **absent** when none is configured, and the server continues
to refuse the keys of every unconfigured feature. Turning elevation on
enqueues the same backfill as `/settings/elevation`.

### 4.5 Privacy zones (`privacy_zones`)

The step has one goal: help the account create **at least one zone**. This is
strongly encouraged but never blocking. The §19.7 panel stays verbatim. The
zone map picker (§14.4) works as follows:

- search for an address when geocoding is configured, or click/drag on the map
  to choose the centre; `setup.privacy_zones.place_hint` explains both the
  choice and the radius adjustment. **No marker is drawn until a position has
  been chosen**;
- a radius slider shows the circle. Latitude and longitude move into a
  collapsed « Saisir les coordonnées » disclosure
  (`setup.privacy_zones.coordinates_toggle`); these numeric fields remain the
  accessible, keyboard-operable source of truth (§14.4);
- the name is prefilled with « Domicile »
  (`setup.privacy_zones.default_name`) and stays editable. « Ajouter cette
  zone » (`setup.privacy_zones.add`) submits `POST /setup/privacy-zones`, which
  creates the zone and re-renders the step with its zone-created flash.

Created zones appear as a simple list — check icon, name and radius — followed
by « Ajouter une autre zone » (`setup.privacy_zones.add_another`). There is
**no « Gérer mes zones » link**: that destination left the wizard. While the
account has no zone, `setup.privacy_zones.no_zone_warning` clearly explains
that the start and finish of published activities can reveal where the member
lives, and « Passer cette étape » remains a secondary action. Once the account
has at least one zone, the primary forward action reads « Continuer »
(`setup.actions.continue`).

This inline creation is the single exception to §8.5's "collections stay
collections" rule.

### 4.6 Public profile sharing (`sharing`)

Titled « Ce que les autres voient de vous »
(`setup.steps.sharing.title`). `profile_statistics_audience`,
`profile_records_audience` and `discoverable` use the same fields, labels and
audience options as `/settings/profile`, with the §19.38 and §19.39 texts
verbatim. The §19.38 panel comes **before the choices**. There is no preview
or mock public-profile card.

### 4.7 Notifications (`notifications`)

The in-app notification switches as on `/settings/notifications`, **without**
the iOS push card and **without** `together_detection_enabled`. Switches are
grouped under three headings (`setup.notifications.groups.*`):

- **Abonnements** (`follows`): follow requests and follow accepted;
- **Réactions et commentaires** (`interactions`): reactions, comments,
  participation requests and participation confirmed;
- **Publications et imports** (`publications`): publication activated,
  auto-published, auto-publication failed, import connections and webhooks.

Every switch keeps its existing conditional rendering; in particular, import
connections and webhooks appear only under their current conditions.

### 4.8 Done (`done`)

A short closing message, a reminder that everything is in Settings, and one
link: « Importer une activité » only when the account has no workout,
otherwise « Aller à mon espace » (`/me`). Its action is right-aligned on every
platform; otherwise the done screen is unchanged. Finishing is a **link**,
never a form button: the unsaved-changes guard (§14.3) would treat a button as
another form's save.

## 5. Presentation, step anatomy and progress

**Presentation (browsers).** `/setup` is a page drawn as a dialog, not a
modal use (DESIGN.md §10.9, §10.29). It renders in its own standalone `setup`
layout: no topbar, no bottom bar, no footer; a sunken backdrop and ONE
centred elevated card. The card borrows the modal-layer shadow — the explicit
exception to DESIGN.md §5.5, where a resting card has no stronger shadow than
Tabler's — takes roughly Bootstrap `modal-lg` as its max width, and keeps its
natural height: the page scrolls, with no inner scroller and no viewport-pinned
footer (§14.3). The skip link, the flash, the demo strip, the dev-tools bar hook
and the unsaved-changes dialog still render in this layout. On phones the card
is full-width with minimal margins and nothing scrolls sideways. URLs (§3), the
one-time redirect and the atomic stamp (§2) and the no-JS behaviour are
unchanged.

**Dialog header.** A « ‹ Précédent » link (`setup.dialog.back`) on the left
when a previous available step exists — absent on the first step; on done it
goes to the last step —, the title « Configuration guidée » as the `h1`, and
a `×` close link on the right whose accessible name means "Close — later"
(`setup.dialog.close`), linking to `/me`. There is no Escape binding. Back is
a link, so the unsaved-changes guard (§14.3) asks when the form is dirty.

**Step body.** The §10.27 step indicator, then the step: a §10.28 emblem
before the `h2`, the `h2` title and a plain-language intro stating why the
choice matters. Fields reuse the existing settings labels; the wizard uses its
own short didactic hints where the settings hints are expert-oriented. Every
§19 panel shown stays verbatim. There are **no preview wells** on any step.
Each step's `h2` receives focus on load (`tabindex="-1"`, autofocus) unless an
error summary is present — then the summary takes focus, as today. Step
changes and focus moves carry no transition or animation (DESIGN.md §16).

**Wizard footer.** The footer and the welcome actions are the explicit
exception to §10.3's action-group placement: they are **right-aligned on every
platform**, with the secondary action first and the primary action at the far
right. On ordinary steps the visual order is therefore « Passer cette étape »
(secondary link to the next available step), then « Enregistrer et continuer »
(primary button that saves and advances). On the welcome it is « Plus tard »,
then « Commencer ». The markup follows that same secondary → primary order,
so Tab and screen-reader order match the visual order at every width; no CSS
reversal is used. « Passer » remains a link, so Enter still submits the primary.

The zones step's footer follows §4.5: while no zone exists, only the secondary
« Passer cette étape » link appears; once at least one zone exists, the primary
« Continuer » link appears at the far right. « Ajouter cette zone » belongs to
the separate zone-creation form, not to this footer.

**Feedback.** No per-step « Réglages enregistrés » flash any more: advancing
is the confirmation. The zone-created flash stays.

**Progress** is the §10.27 component: a `<nav>` with an accessible label
containing an `<ol>` of the step links, the current one with
`aria-current="step"`, counted over the available steps only (welcome and done
excluded). The separate visible line « Étape %{current} sur %{total} — %{name} »
is **removed** because it duplicated the indicator. The same position text
(`setup.progress.current`) remains **visually hidden**, for assistive
technology only. Below `md` the step labels are visually hidden and only the
numbered circles show; the indicator never scrolls horizontally.

## 6. Re-run entries

The wizard can be re-run at any time. Two entries, both labelled
« Configuration guidée » / "Guided setup" (`navigation.setup`):

- the **account menu** (`app/views/layouts/_account_menu.html.erb`), **without
  an icon** — it is no longer the only entry carrying one. The companion
  bridge item (`data-bridge-item="setup"`) may keep its icon in the bridge
  payload;
- the **`extra` slot of the `/settings` hub** — not in the settings side
  navigation.

Re-running never re-stamps `setup_prompted_at` and never re-triggers the
one-time redirect.

## 7. iOS companion

The same flow runs in the companion, in the normal `application` layout — the
native screen is the frame, so the browser's dialog backdrop and card (§5)
are not rendered there. `/setup` gets pull-to-refresh disabled in the
companion's path configuration (separate repository, separate release), so a
pull cannot discard entries (§7.7). The theme field is hidden there, as on
`/settings/appearance`. A native modal sheet (`"context": "modal"` in the
path configuration) is a later companion follow-up, not part of this
contract.

## 8. Privacy boundary

Nothing in the wizard federates. It edits existing account settings through
their model validations and creates privacy zones through the same model and
the same validations as `/settings/privacy-zones`. No publication, no Note,
no delivery is created or modified by any step.

## 9. Verification

- `spec/requests/setup_spec.rb`: the offer (each landing action, each
  exclusion, the atomic stamp, the single redirect across tabs, the flash),
  the reserved username, every step's availability, the unknown-step
  redirect, the save-and-continue and 422 paths, the zone creation, the
  release-notes interplay, the re-run entries, the dialog header (Back link,
  close link), the step `h2` focus and the absence of the per-step saved
  flash.
- `spec/i18n/locale_completeness_spec.rb`: the `setup.*` keys in all five
  locales.
- The demo seed runner stamps `setup_prompted_at` at creation;
  `spec/seeds/` checks it.
