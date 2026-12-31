# Architecture

The code in `lib/` is split into layers. Each layer may only depend on the
layers listed for it, so UI never leaks into data code, features stay
independent, and shared pieces stay reusable.
`test/architecture_test.dart` enforces these rules on every test run (and so
in CI) — a change that breaks them fails the build.

```
main.dart ──► app/ ──► pages/<feature>/ ──► widgets/
  │ │
  │ ▼
  └──────► providers/ ──► data/ ──► models/
  ▲
  core/ (used by every layer except models)
```

| Layer | What lives there | May import |
|-------|------------------|------------|
| `main.dart` | Startup: load storage and app info, then run the app with them. | `app`, `core`, `data` |
| `app/` | The app shell: `MyApp`, home screen, bottom navigation, the menu. | `core`, `models`, `providers`, `pages`, `widgets` |
| `pages/<feature>/` | One folder per feature (notes, shop, planner, other, security, backup, settings). A feature never imports another feature — shared UI goes to `widgets/`. | `core`, `models`, `providers`, `widgets` |
| `widgets/` | Reusable, feature-agnostic UI: dialogs, selection mode, empty state, app bars, input sheet. | `core` |
| `providers/` | App state (Riverpod notifiers): the rules for changing notes, shop items, … Every change is saved through `data/`. | `core`, `data`, `models` |
| `data/` | Storage: reading and writing files. The only place that touches `dart:io`. | `core`, `models` |
| `models/` | Plain immutable value classes with JSON conversion. No Flutter, no imports at all. | — |
| `core/` | App-wide basics: theme (the only file allowed to define colors), ids, app info, encryption (`crypto.dart`). | — |

## Other rules (also enforced)

- Imports are always `package:the_app/...`, never relative.
- Colors come from the active theme's palette (`context.colors`, an
  `AppPalette` defined in `core/theme.dart`); no `Colors.*` (except
  `Colors.transparent`) or `Color(0x…)` anywhere else, so every screen
  follows the chosen theme.
- No `print`; use `debugPrint`.
- A feature that opens another feature's page does it by route name
  (`core/routes.dart`); `app/` maps names to pages, so features still never
  import each other.
- Scrolling lists in `app/` and `pages/` are `PullDownList` (reach mode),
  not plain `ListView`s; the few exceptions are listed with a reason in
  the architecture test.
- Platform plugins are confined: `path_provider` and `file_picker` to
  `data/` (behind small interfaces like `BackupFiles`, so tests can fake
  them), `package_info_plus` to `main.dart`, `cryptography` to
  `core/crypto.dart` (the app's only encryption code).

## Design checks

`test/design_test.dart` checks every screen against Android's
accessibility guidelines — tap targets of at least 48×48 dp, every tap
target labelled for screen readers, text contrast — and pins what the
requirements ask of the layout (e.g. shop rows are exactly one tap target
high and ≥20% smaller than note rows). Conventions it relies on:

- List rows are one screen-reader element: the content is the label, state
  (checked, selected) is a semantic flag. Drag handles and selection ticks
  are decorative (`ExcludeSemantics`); reordering is offered to screen
  readers as the list's "Move up/down" actions.
- Highlights (selection) never change a row's size.
- Layouts must survive a 2× system font size without overflowing.

## Encryption keys

`core/crypto.dart` is the only encryption code. Keys form a small
hierarchy (envelope encryption):

- **Password key** — derived from the master password with Argon2id
  (parameters and salt stored in `security.json`). Never stored.
- **Data key** — random; encrypts locked notes. Stored only *wrapped*
  (sealed) with the password key, next to a check value for the password.
  Changing the password re-wraps this one key in a single atomic write.
- **Session** (`providers/session_provider.dart`) holds both keys in
  memory while unlocked; nothing unwrapped is ever written to disk.
  `app/privacy_curtain.dart` covers the whole app as soon as it starts
  leaving while unlocked (inactive or hidden), so the frame Android keeps
  for recent apps and for coming back shows nothing protected; it lifts
  on resume, after the session has decided whether to auto-lock (L8).

Every sealed box is bound to a purpose string (`context`), so data sealed
for one purpose can't be passed off as another. A locked note's content is
sealed for that note's id, so it can't be moved into a different note; its
title stays plain text so the list can show it. Only `NotesNotifier`
seals and opens note content, and plain content of a locked note is never
accepted (`updateNote` refuses it). Its encrypted changes run one at a
time, in order, and one still pending is dropped if the note is restored
meanwhile (Discard), so it can't undo that.

Removing the master password first unlocks every locked note in one
write and waits until it's on disk; only then is the password removed. If
any note doesn't open, nothing changes. A crash at any point leaves either
the password or plain notes, never locked notes without a password.

**Fingerprint unlock** (`providers/fingerprint_provider.dart`, L6) keeps
the *password key* in Android's keystore (`data/fingerprint_vault.dart`,
via `biometric_storage`): encrypted with a keystore key that needs a
fingerprint for every use (strong biometrics only) and is voided when a
new fingerprint is enrolled. A fingerprint gives back the password key,
which unlocks the session exactly as typing the password would (it must
unwrap the data key). The password itself is never stored. The salt of
the password the key belongs to is noted in `preferences.json` (phone
only, not in backups); when the master password changes, is removed or
reset, the stored key is cleared. Tests use a fake keystore.

A forgotten password is reset (`providers/password_reset_provider.dart`)
the same way round: locked notes and the content of locked sections are
deleted and on disk first, then the password goes. Section locks clear
and the session locks as soon as it does. The reset button has to be held
for ten seconds (`resetHold`); a plain tap returns `ResetChoice.tapped`
and blocks the reset (`Preferences.resetBlockedUntil`, phone only) until
the next unlock or a day later.

What a section holds as a whole (the planner: tasks, routines and
reminders) is counted and cleared in one place,
`providers/section_data_provider.dart`, used by that reset and by
Settings → Clear data (D7), which saves before saying it's done.

Backups keep locked notes sealed and carry the master password record
(as in `security.json`) that holds their key. Restoring on a phone without
a master password adopts that record (saved before the notes); otherwise
the notes are opened with this phone's key or the backup's, and re-sealed
under this phone's.

Section locks (`settings.json`) are a gate in the app shell, not
encryption: `SectionGate` shows a lock screen instead of the section's
page while the section is locked and the app is locked, and the home
screen closes anything open on top of it when that happens.

The Hub's pages lock on their own too (O7): `pageLocksProvider`, saved in
the same `settings.json` under `pageLocks` (page ids; a file without them
has none). Every Hub page opens behind a `PageGate` (`pages/hub/`), which
shows the same `LockedScreen` (widgets/) in place of the page while it's
locked and the app is locked, and the page itself once unlocked, so a
notification's target simply waits behind it. A page lock is independent
of the Hub's; either closes it. Backups ask for the password while any
page is closed, a password reset clears locked pages' data
(`SectionData.clearOf`), and medicine reminders leave names out while the
Medicine page is locked.

The note editor gets a locked note's text already decrypted, plus the key
to save it with; it closes (after saving) when the session locks, so
decrypted text never stays on screen after locking.

## Planner timeline

A planner task has a day and, since planner.json version 3, a start and
an end in minutes from midnight; `freeSlots` gives the gaps of a day, and
`PlannerNotifier.addTask` refuses overlaps. `planner.json` has its own
format version (`AppStorage.plannerFormatVersion`), so an older app sets a
newer planner file aside instead of dropping the times.

## Backup files

`data/backup.dart`: since version 34 a backup is a zip (`Backup.zip`):
the JSON document (`Backup.encode`, or `encodeEncrypted` with the
master password's key) as `backup.json`, and the Documents page's
pictures as `pictures/<id>`, stored uncompressed (they're JPEGs), each
sealed with the same key in an encrypted backup
(`DocumentFiles.sealBytes`). `BackupFile.read(bytes)` tells the formats
apart by the first bytes (`PK\x03\x04`: a zip; else the JSON document
alone, as every version before 34 wrote it) and only takes picture
entries whose names are plain ids. `BackupExporter.snapshot` is the
data as it is now, without pictures (Undo needs no more: restoring never
deletes a picture); `full` adds the pictures for writing a file.

## Documents' storage

`documents.json` (version 1) holds the list; `data/document_files.dart`
the pictures, one file each in `documents/`, written to `<id>.tmp` and
renamed (a `.tmp` is never listed; one left by a crash is deleted at a
clean-up). A picture is
never changed once stored (turning it is a field of the document), so
ids can be shared (a restored copy) and a restore writes only the ids
missing. `DocumentsNotifier.cleanUp`, on every start, deletes the files
no document refers to, unless `documents.json` couldn't be read (then
its pictures are kept for it). Pictures added this run and not yet
saved with a document (a form still open) are kept, with their `.tmp`
while being written.

## The Documents page

`pages/hub/documents.dart` (the list, its search and filter, the kind
chooser), `document_page.dart` (the form: a draft saved through
`DocumentsNotifier.save` once it isn't empty, `DiscardScope` comparing
its JSON with how it opened), `document_pictures.dart` (`DocThumb`,
reading a picture through `documentPictureProvider`, decoded small;
`DocumentViewer`), `barcode_pages.dart` (the crop step and Show barcode).
The camera, gallery and Download go through
`providers/document_pictures_provider.dart` (pictures stored as soon as
they're taken) to `data/document_camera.dart` (image_picker; the gallery
channel), faked in tests by `FakeDocumentCamera` / `FakePhotoGallery`.
A crop is cut by `core/picture_crop.dart` with `dart:ui` (decode, draw
turned, encode PNG). Show barcode holds `KeepScreenOn` and
`FullBrightness` (`core/screen.dart`, the window's brightness).
Codes: `core/barcode_reader.dart` reads a `GreyImage` (shop barcodes
by its own row reader, QR by zxing2), `scanPicture` in
`core/picture_crop.dart` makes the grey picture with `dart:ui` and reads
it in an isolate; `DrawnCode` (`barcode_pages.dart`) draws a read code
with the `barcode` package. Show barcode handles its gestures itself
(a `Listener`: one finger moves, a second tap held zooms, two fingers
pinch) and keeps where it's left in the document (`codeView`).
Reminders: `planDocumentReminders` in `providers/document_alerts_provider.dart`,
planned with the others by `ReminderPlanner` (which also listens to the
page locks: locked, the names are left out).

## Documents' encryption

`DocumentsNotifier` follows the Documents page lock and the session's
data key (`follow`, from `documentsProvider`'s listeners). Encrypted,
`documents.json` is `{sealed, index}`: the list sealed with the data key
(saved one after another, each with the key it was made under), and an
index without names for counts and reminders while it's closed. Closed
(the app locked), the state is empty and nothing is saved, replaced or
cleaned up. `reconcile` seals or opens the list and the pictures until
they match the lock (each picture replaced whole via `.tmp` and rename;
`DocumentFiles.isSealed` tells each file apart, so a run cut short reads
fine and is finished on the next unlock). Backups of a locked page carry
`documentsSealed`, the pictures as stored and the master password
record; `BackupImporter.openDocuments` opens them (this app's key, the
encrypted file's, or the backup's password asked), and
`DocumentsNotifier.storePicture` seals them again if this app's page is
locked. Removing the master password calls `openAll` first.

## Restoring part of a backup (D10)

`BackupImporter.restorePart` takes the ids picked, by kind
(`BackupPart`), and adds those things to what's in the app instead of
replacing it: notes on top, list items at the end. Something with an id
still in the app comes back as a copy with a new id and "(Copy)" after
its title (`copyTitle`) (a locked note is
opened and sealed again, as its seal names its id); planner tasks and
routines go through their notifiers' `restoreTask` / `restore`, so one
whose time is taken (or that is still there) is left out and counted. A
medicine brings its dose marks (renamed with a copy's id). Locked notes
are re-locked as in a full restore. Undo is a full restore's: the data as
it was before. The page picking them is `pages/backup/restore_part.dart`.

## Android's own backup

The app keeps Android's Auto Backup on (the default), except for the
Documents page (`documents.json` and `documents/`, excluded by
`res/xml/backup_rules.xml` and `data_extraction_rules.xml`): its
pictures would soon pass Auto Backup's 25 MB limit, over which nothing
at all is backed up. Otherwise:
if Google backup is on in the phone's settings, Android copies the app's
files to a hidden area of the Google account, end-to-end encrypted with
the phone's screen lock (Android 9+), and puts them back when the app is
installed again. It's a safety net beside the app's own export. The
fingerprint key doesn't move with it (it lives in the phone's keystore);
fingerprint unlock is just turned on again.

## Themes and preferences

`AppPalette` (in `core/theme.dart`) holds a theme's colours; `AppTheme.of`
builds the app's look from one, and widgets read it with `context.colors`.
The chosen theme and other look-and-feel choices are `Preferences`, kept
in `preferences.json` on the phone (not in backups), as are a Hub page's
settings (Medicine's reminders, follow-up, dot and pause; O12): they're
about this phone, and missing values read as defaults, so the file needs
no version. The design checks run
every screen in every theme.

Custom icons (the Hub tiles) are SVGs in `assets/icons/`, drawn in
black and tinted with the theme's accent when shown (`flutter_svg`), so
they follow every theme like the built-in icons.

## Actions at the bottom

Pages put their actions in `BottomActions` (round buttons as the floating
action button), never in the top bar. `HandTracker` (around the whole app)
notes which half of the screen each touch lands on; when the buttons
appear they take that side and keep it — bottom right in order, or bottom
left mirrored. Content leaves `BottomActions.contentClearance` free below
it, so nothing hides behind them.

## UI conventions

Written down after the to-do page broke several (Review of
1.4.0). Check a new page against these, and against a page like it
(Shop for lists), before building it.

- **Adding** is the page's main action: a round **+** in the app's add
  button look (the theme's FAB colours: `FloatingActionButton` on the
  main tabs, `BottomAction(primary: true)` elsewhere), at the bottom.
  Not a grey button.
- **Buttons at the bottom** follow the hand (`BottomActions`), except
  where they're fixed to the right (Medicine).
- **Deleting several** (selection, "completed" lists): ask with
  `showDeleteConfirmDialog` ("This cannot be undone."), and then **no
  Undo** after it (the dialog said there's none). Deleting **one** thing
  from its menu: ask or not, but say so with a toast that has **Undo**.
  Deleting something important (an important medicine, all data): type
  DELETE (`showTypeToConfirmDialog`).
- **A list's own action** (e.g. *Delete all* of Completed) is a quiet
  text button on its section's header line, not a red round button.
- **Holding** a row selects it, or edits it where there's no selecting
  (the to-do); done / bought rows can't be edited.
- **Toasts** only say what happened when it isn't plain on screen, and
  carry **Undo** when it can be undone. A new one **replaces** the one
  showing (`hideCurrentSnackBar` first), so they never queue
  up; the architecture test checks it.

## Back button

The home screen owns the only back handler for the main sections (Flutter
calls every back callback on a screen, so several would all fire). It
closes an open menu first, then offers back to `BackHandlers` registered by
pages (selection mode uses `SelectionPopScope`), and only then runs the
"press back again to exit" logic.

## State and persistence

- Each feature has one `StateNotifier` holding an immutable list; pages read
  it with `ref.watch` and change it only through the notifier's methods.
- Notifiers save every new state through `AppStorage` (one JSON file per
  feature, crash-safe writes). Storage is loaded once in `main` and
  injected with a provider override; tests inject in-memory storage.
- Slow work (key derivation) runs in a background isolate. Widget tests
  run it for real with `tester.runAsync`, via the `settleBusy` helper.

## Markdown in notes (N9)

Notes are stored as plain text; Markdown is only *shown*. `core/markdown.dart`
splits a note's text into styled runs (headings, list markers, bold,
italic, strike; the symbols themselves as faint markers) and works out
list continuation on Enter. `widgets/markdown_text.dart` applies it: a
`TextEditingController` whose `buildTextSpan` styles the runs (the text is
never changed, so the cursor, undo and saving work as for plain text), and
an input formatter for Enter in lists. Formatting symbols are drawn as
nothing (no width, transparent) except on the lines the cursor is on
while the field has focus, so the note reads clean but stays editable.

Checkboxes (N15) aren't characters of a font: a checkbox's `[` and mark
are drawn as a square space (an em space and a zero-width one, two for
two), and `CheckboxBoxes`, a render object around the field, paints a
box over each from the field's own layout (like `LineNumbers`).
`CheckboxTaps` ticks one when its box is tapped. Phones' fonts drew ☐ /
☑ at their own size and colour, so the app doesn't rely on them.

## The Introduction note (N16)

Not a stored note: a page (`pages/notes/introduction.dart`) and a tile
at the top of Notes. Its text is `assets/introduction.md` (the guide,
kept up to date with the features) followed by the version's section of
`CHANGELOG.md`, which is bundled too (`core/changelog.dart` finds it;
`data/bundled_text.dart` reads the files). Whether it shows, and whether
it's new, are preferences: `main` passes the version this start is
(`startedVersionProvider`), and a version not seen before brings it
back. Most tests don't pass one, so their Notes hold only their notes.

## The to-do note (N18)

Like the Introduction, a tile at the top of Notes (under it)
and a page (`pages/notes/todo.dart`), not a stored note. Its list is
`List<TodoItem>` (`models/todo_item.dart`: id, text, done) in
`todo.json` (version 2; 1 had no `done`) and in backups (`todo`, backup
v15; v16 with `done`), counted and cleared with Notes (`SectionData`).
Like Shop, one ordered list shown as two (to do, *Completed*);
`TodoNotifier.toggle` moves a thing between them, `deleteCompleted`
clears the done ones. Done, it remembers (in memory, `_left`)
the thing's place among the things to do and those as it left them (ids,
waiting or not); back, it goes to that place if they're unchanged, else
to the end. The
`todoNote` preference turns the tile on and off (the list stays); like
the Introduction it only shows in the app as started
(`introductionAvailableProvider`), so tests that don't ask see only their
notes.

Its options: `TodoItem.waiting` (`todo.json` v3, backup v21)
and the `todoWaiting` preference. With it on, *To do*, a Waiting header
and the waiting ones are one `SliverReorderableList`, so a drag can cross
the header; `TodoNotifier.place` takes both lists' ids and sets each
one's flag by where it landed. The lock is `TodoLockNotifier`
(`section_locks_provider.dart`, `todoLocked` in `settings.json`), as a Hub
page's: `todoClosedProvider` turns the page into a `LockedScreen` and the
tile into *Locked*, counts in `anySectionClosedProvider` (backups ask),
and the app closes the page when it locks while on Notes.

## Automatic backup

`providers/auto_backup_provider.dart` (`AutoBackup.run`) writes a plain
backup (`BackupExporter.full`, zipped) once a day into the folder picked,
when `HomeScreen` starts or comes back; not while a section is closed.
The folder is Android's: `data/backup_folder.dart` talks to
`MainActivity` over `the_app/backup_folder` (`pick`: the folder picker,
with a persisted permission; `write`: a new document named
`<name>.partial`, renamed to `<name>` once written, then leftovers and
the oldest beyond `keep` deleted; `list`: the finished backups with
their sizes and times; `prune`: the oldest beyond `keep` deleted; all
off the main thread). The folder, its name, the last time (moved only
when a write succeeds), a failure flag, how many to keep (1–14) and each
backup's picture count are in `Preferences` (this phone only).
`autoBackupFolderProvider` reads the folder for the Backup page's chip
and overview. Tests use `FakeBackupFolder`, which keeps its files as the
real folder does.

## Recipes

Recipes as text (`providers/recipe_transfer.dart`): pure
export / parse functions over `Recipe` and `IngredientBook`, and
`importRecipe`, which takes the two notifiers (so it's tested without
widgets); the page side (`pages/hub/recipe_transfer_sheet.dart`) only
copies, pastes and asks.

Import / export for any page. `widgets/transfer_sheet.dart`
holds the menu (Import, Export, Agent instructions) and the sheets (a
list to tick: what to export, what's in pasted text before importing),
driven by a `TransferKit<T, I>` a page fills in (its things, export,
agent instructions, parse, an imported one's name and detail, whether
one like it is there, import). Recipes' format is version 2
(`the-app/recipes`, a list); version 1's one recipe and a bare list or
recipe are still read. `agentInstructions` gives the rules and a general
example (`exampleRecipe`), not one of the user's recipes. A page using
it puts its button in its top bar (`appBarActionsAllowed`).

`models/recipe.dart`: `Recipe` (name, prep minutes, `RecipeType`, its
`RecipeIngredient`s, the method as Markdown) and the ingredients list
(`IngredientBook` → `IngredientSection` → `Ingredient`), in
`recipes.json` and `ingredients.json` (both version 1) and backups
(v20). A recipe's ingredient keeps the list's id **and** its name, so it
stays whole if the ingredient is deleted or the list isn't restored;
`IngredientsNotifier.rename` renames it in recipes too. Restoring part of
a backup brings a recipe's ingredients the list lacks (`withIngredients`).
*To Shop* (`sendToShop`) reads a quantity as Shop's weight or count
(`shopQuantityOf`), else none. Quantities stay text, written by the
picker (`Amount`, `amountText`, `readAmount`; "2", "200 g",
"1½ tsp", "2 tbsp"), so older typed ones still read. The first
ingredients section is pinned on top (`moveSection` and
`deleteSection` leave it). Before a sheet or page opens over a recipe in
edit mode the text fields lose focus: closing it would give the method
its focus back and scroll to its cursor. The pages: `pages/hub/recipes.dart` (the
list), `recipe_page.dart` (view and edit modes; edit saves as it goes,
with its own Undo and Discard), `ingredients.dart` (edit and pick
modes; one `SliverReorderableList` of section names and ingredients, so
a drag can cross sections). The pages opened from Recipes sit in a
`PageGate` too, so a locked Recipes page closes them. While a recipe is
open the screen stays on: `core/screen.dart` → `MainActivity` over
`the_app/screen` (`FLAG_KEEP_SCREEN_ON`, which Android drops in the
background by itself).

## The food tracker (O14): removed

Removed: its pages, models, provider and icon. On
opening, `AppStorage` deletes an old `food.json`; a backup's `food`
(v22 on) is no longer written and is ignored when one's restored (the
format's otherwise the same, still v33). `HubTool.fromId` drops the
stored `food` from a Hub layout or a page lock.

## Pip, the pet

His brain: `core/pip_brain.dart` is one library in parts.
`PipBrain` (the class, in `pip_brain.dart`) keeps what he is and does
every moment: his place, his activity and its clock, [play] and
[_start] (every activity starts there), [show] (his life: awake,
asleep, off), the step loop, standing and walking, his frame, face,
lift and stretch, entrances, and the constants each part uses (static,
so the room and tests read `PipBrain.stationWidth` and the like). Each
concern is a part with a small state holder (a field on the class,
e.g. `_st`) and an extension holding its doings:
`pip_brain_battery.dart` (`_bt`: a battery given, changed),
`pip_brain_station.dart` (`_st`: the charging station and its drone),
`pip_brain_events.dart` (`_ev`: bugs, a flower, a butterfly, a ball, a
shooting star), `pip_brain_looks.dart` (`_lk`: hats, the medicine
reminder, meals, his screen), `pip_brain_outings.dart` (`_out`:
adventures, the ski bus, Pip Home's previews), `pip_brain_places.dart`
(`_pl`: quest work, his house, the walks between), and
`pip_brain_weather.dart` (`_wx`). `pip_brain_types.dart` holds the
enums and [mayStart], the one table of what may start during what. A
part reaches another only through its extension's members (e.g.
`_stepFetching`, `_clearOfStation`, `run`); its state holder is only
its own, and the core touches none: the architecture test holds it.

Charging station: `data/power.dart` asks `MainActivity` over
`the_app/power` (the sticky battery state: plugged in or not) and hears
`the_app/power_changes` (power connected / disconnected, a receiver
registered only while listened to). `PipPowerNotifier`
(`pip_life_provider.dart`) asks at first and again while he's looked at (every 5 s at most),
keeps the answer in `Preferences.pipPlugged` (this phone only), and
tells `PipLifeNotifier.setCharging`, which takes his energy as it is
then: while charging `PipEnergy.chargingLevelAt` lets it drain as ever
but never below `chargingFloor`; `segmentsAt` shows what he
has (it used to keep the segments he was plugged in with,
which, with `pipPlugged` restored after a restart, could look full for
days). `PipLink.chargeTick` (`PipLifeNotifier.chargeTick`: a
segment, up to full, on again if off) is called by the room every
`PipBrain.chargeEvery` (30 s) of its ticker while he's `charging`, and
once when `PipBrain.takeDroneCharge` says the station's drone charged
him (the drone is the brain's: `droneDue`, `DronePhase`, `drone` for the
painter; not moving, `sendDrone(animate: false)` simply does it). His room reads `PipLink.plugged` every second and calls
`PipBrain.setPlugged` (animated only once he's been looked at). The
brain owns the station (where, how far up), the plug and his floating
hands as positions; `pip_room.dart` only draws them.

`PipLife` (`models/pip_life.dart`: birthday, name) is his lasting data,
in `pip.json` and backups (v17); his age is worked out from his
birthday (`ageOn`). `PipBrain` starts as an `egg` when he isn't
hatched: `tapEgg` counts taps (cracks at 1, 3, 5; the 7th starts
`hatching`), and the room reports the hatch (`onHatched`), which records
his birthday. Letters for him are `core/pixel_font.dart` (3 x 5 glyphs)
drawn by `widgets/pixel_text.dart` on the room's pixel grid.

One system for his world, so nothing shows or plays where it
doesn't belong. `core/pip_scene.dart`: a `PipPlace` (the menu's `room`,
Pip Home's `home`), the `DayPart` from the clock (`dayPartAt`:
by `sunTimesOn`, sunrise and sunset for the date at `sunLatitude` on
the time zone's meridian, an hour later in summer time), a
`PipBackground` (each gives its sky per part of the day), and `PipProp`s
(stars, moon, sun, clouds; later snow, hats...), each declaring the
places, parts of the day and backgrounds it shows in. `PipScene.at` is
the one place that works out what's showing (with the real
moon's phase, `moonPhaseAt`, counted from a known new moon; no moon
drawn at a new moon); `PipRoom` only draws it. It also takes
the `Season` (by the month), the day's `PipOccasion` (Halloween,
New Year's Eve, Orthodox Christmas on 7 January, Orthodox Easter) and the weather
(an Open-Meteo WMO code, read by `core/weather.dart` into a
`WeatherKind`), and a `PipLook` (what Pip Home tries on, over all of
it); the field's props (trees, leaves, petals, pumpkins, bats, the
festive pine, the badnjak, fireworks, eggs, rain, snowfall, lightning, fog) are
decided there, a grey sky hiding the sun, moon and stars.

The rain radar, optional: `RadarApi` (`TomorrowIoApi`, with
An own key in `InternetSettings.radarKey`; settings aren't in
backups) answers whether it's raining or snowing now, as a WMO code
(`wmoFromTomorrow`), or null when dry. `WeatherNotifier.refresh` asks it
after Open-Meteo: its rain or snow replaces the report's code
(`WeatherReport.withRadar`, `radar: true`), dry leaves Open-Meteo's sky;
failing, the report is Open-Meteo's and `WeatherFetch.radarFailed` says
why. With a key a report is stale after 14 minutes (`radarStaleAfter`),
so the 15-minute timer asks it every time.

The weather: `data/weather_api.dart` (the only network code,
`dart:io`'s `HttpClient`; `OpenMeteoApi`, a fake in tests) searches
places and fetches the weather now; `providers/weather_provider.dart`
fetches while Internet Access's weather is on (`WeatherNotifier`: on
turning on or a new place, then when the report is over an hour old,
checked every 15 minutes; kept alive by `app.dart`) and gives the sky
its code (`skyWeatherProvider`: a report up to 3 hours old). Settings,
places and the last report are `Preferences.internet`
(`models/internet.dart`; this phone only).
What he does goes through one table too: `mayStart(activity,
animation)` in `pip_brain.dart`, and `play` asks it first (nothing
interrupts the egg, the hatch or coming up). New props and animations
add a row to these tables; tests check the tables, not each screen.

`PipBrain.enter(PipEntrance)` (ground, sky, side) and the
events (`bugHunt`, `showing`, `flower`, `butterfly`, `ball`,
`stargazing`, `dancing`) are activities like the others, each with its
row in `mayStart`, started now and then from standing (`_maybeEvent`) or
from Pip Home's list (`play`), and run to their end by the room when it
doesn't animate. The brain gives positions (`bug`, `sword`, `flower`,
`butterfly`, `ball`, `shootingStar`, `fist`, `landingDust`, `spin`) and
`screenShow` (a `PipScreen` on his screen); `pip_room.dart` draws them
and `PipSprites.screenFrame` the screen pictures. The room picks an
entrance from its `entrances` (the menu all three, Pip Home ground and
sky) the first time and after `PipBrain.awayFor`, using `PipLink.now`
and `leftAt`; `PipLink.notifiedBetween` (the notification log) says a
notification came since its last look. The sky's colours are stops
(`PipBackground.stopsAt`), sampled into bands.
The brain queues `PipBuzz`es where something hits;
`takeBuzzes` hands them to the room's tick, which buzzes the phone
(and drops them when it runs an event to its end unseen).
Most animations buzz on their marks: `_buzzOn(mark, dt,
buzz)` queues one when the activity's clock `_t` passes `mark` this
step (`_passed`; the battery swap passes its own `_picking` clock and
`_batteryLanded`); the room buzzes itself for a charged segment.
`PipSprites.screenTurned` turns a screen picture so it reads right when
he's drawn mirrored.
From 1.16.0: `PipLink.medicineDue` (the red dot's rule, read
fresh) sets `PipBrain.medicineDue`; while it's set, the
brain's step starts the pill (`reminding`) whenever he's standing or
walking, before `_maybeCharge`, so it stays until marked; `showing`
gives way only to falling asleep or running out (`mayStart`). `recipeReadProvider` holds
when a recipe was last open 5 minutes (the recipe page's minute timer);
`PipLink.recipeReadAt` hands it to the room, which starts `eat` within
`PipBrain.eatsWithin` and keeps `ateFor` so it's once a reading. The
brain gives `plate` and `crumbs`; the plate's hands come from `mitts`.
Hands go by his casing, not his box: `PipBrain.bodyInset` and
`handBeside`. Changing his battery is a timeline in `fetching` (`handIn`
… `pickEnd`): `battery` (the new one, carried and pushed in), `oldBattery`
(pulled out, thrown), `batterySlot` and the hand in `mitts`. The old
and new ones are drawn before him, so in the slot they're behind his
casing.
`pipFrameOf(brain)` (pip_room.dart) picks his frame: his
body and face, or a screen picture (charging or shown), turned
(`PipSprites.screenTurned`) when he faces left so it reads right
mirrored. Hats: `PipBrain.hat` (the party hat while `birthday`, which
the room sets from `PipLink.partyHat`; or one `tryOn`'d, Pip Home's
Hats), drawn by the painter right after his body inside the same moves
(mirror, stretch, tilt, spin), from `PipSprites.hatLeftOf`
(centred on `hatCentre`, over his antenna) and `hatBottom`;
`hatBeside` (asleep) puts it on the ground beside him. `PipBrain.dayHat` from `PipLink.hatToday` (`core/pip_hats.dart`: `pipHatOn`, days of the year and steady random days) when there's no party hat.

Dates: `models/date_entry.dart` (`DateEntry`, `DateBook`:
`on`, `nextFrom`, `upcoming`, `birthdayOn`), `datesProvider`
(dates.json), `planDateReminders` and `datesDotProvider` (the green dot,
via `hubToolNewsProvider`/`hubNewsProvider`, red winning) in
`dates_alerts_provider.dart`; `DatesTarget` opens the page from a
notification. Preferences keep `datesReminders`, `datesPausedUntil` and
`datesSeenOn`.

Subscriptions (`docs/SUBSCRIPTIONS_SPEC.md`):
`models/subscription.dart` (`Subscription`: price, about, currency,
every, `SubscriptionState`, a date read by `dateOn` — one that renews
moves on past days gone by — `endedOn`, `cancelDueOn`; `SubscriptionBook`:
`monthly`; the list's order is the page's, `moveTo` sets it
by dragging, `ordered` gone), `subscriptionsProvider` (subscriptions.json, in
backups from v29) and `subscriptionsDotProvider` (the red dot: one to
cancel within its reminder); `planSubscriptionReminders` and the card's
labels in `subscriptions_alerts_provider.dart`; `ReminderKind.subscriptions`
and `NotifyPage.subscriptions` (Preferences `subscriptionsReminders`,
`subscriptionsPausedUntil`); `SubscriptionsTarget` opens the page. The
page (`pages/hub/subscriptions.dart`) lays its cards out two to a row;
`subscription_page.dart` edits one, saved as it changes.
`Subscription.cardExpiryOn` (`CardExpiry` fine / soon /
expired) colours a card's expiry part (`cardExpiryLabel`) orange or red.
`cardExpires` is kept as its month's last day (the constructor
moves any day there), picked with `widgets/month_picker.dart`'s
`showMonthPicker` (three across, four rows; opens on this year) and shown `formatCardMonth` ("10/26").

Heart (`docs/HEART_SPEC.md`): `models/heart.dart` (`HeartReading`, both
blood pressure numbers or neither, at least one of blood pressure and
pulse; `PressureBand` and `PulseBand`, worked out, never stored;
`HeartBook`, always newest first: `days`, `latestPressure`, `latestPulse`,
`lastDays`), `heartProvider` (heart.json, in backups from v35; null in
older ones, which leave the page as it is). `pages/hub/heart.dart` is the
page (its days and History's rows are built lazily) and `ReadingRow`, a
measurement's row anywhere; `heart_reading_page.dart` edits one: a part
not finished (half a blood pressure, a number out of range) keeps what was
saved of it, and `DiscardScope.handleBack` says so on back. `HeartLevel`
is what both kinds of band come down to, for colours and a day's worst.
`heart_visuals.dart` draws the form's beating heart and cuff gauge from the
pure curves in `core/heart_beat.dart`. The heart never stops, so tests that
settle turn animations off (`FakeAccessibilityFeatures`). The stats are
`heart_stats_card.dart`, with `heart_calendar.dart` and the custom-painted
`heart_graph.dart`; everything they show is worked out in
`models/heart_stats.dart`, which holds no Flutter.

His adventures: `core/pip_adventure.dart` has the rules
(the 12:00–18:00 day out, registering 13:00–17:00, the break window,
`levelFor`/`xpFor`/`progressFor`, `titleFor`). `PipLifeNotifier` keeps
his days out right with `_settle` (run before anything that changes his
energy, so his energy at 12:00 is still known): a finished day's XP
banked, today's started at 12:00 or when he's back on before 17:00;
`levelAt` floors his energy while he's out. `PipLink.outing` tells
his room (starting the break when it's due) and `PipLink.level` its
flashes. In the brain he's `PipActivity.adventuring` (a row of `false`
in `mayStart`), driven by `core/pip_run.dart`'s `PipRun` (phases,
the ground's shift, bugs, the knocked-off sword, the tavern and plate;
`seatHeight` puts his body on the bench, `benchLeft` centres it
under him, drawn off the pixel grid as he is),
which the painter draws in screen terms (world x − shift).
XP is ten a minute, worked out from `minutesOut`; while his
room is shown and he's `fighting`, it calls `PipLink.fighting` each
second (`pipHeldXpProvider` holds the XP shown, `shownXpAt`) and, for
each foe `PipRun` reports struck down (`defeats`, a `PipFoe`),
`PipLink.defeated`, which collects the XP (a boss banks
`PipAdventure.bossMinutes` once a day out, `bossDueAt`) and returns
what to show rising (`showXp`).
The weather (`core/pip_weather.dart`: the table of what each
weather does in each activity, `PipTent`, `PipUmbrella`, `PipSnowman`,
`PipSplat`) is lived by the brain in a part file,
`core/pip_brain_weather.dart` (`_PipWeatherState`, the
`PipBrainWeather` extension: the room sets `weather` from its scene
each build; `_stepWeather` every step pitches and packs his tent,
opens his umbrella, melts his snowman; `PipActivity.sheltering`,
`weatherEvent` and `lookingUp` have their rows in `mayStart`). Out, the
run takes `storm`, `snowFoes` and `pace` from the brain
(`RunPhase.toShelter`/`sheltering`, `PipFoe.snowman`).
Each room's brain has its own run, so the field's trees go by
his time out from his life instead (through `treeRun`, which
moves with the run's ground and eases back to that time) (`PipLink.outRun`, synced each
second into `PipBrain.outRun`, read by `fieldPassing`), standing still
at his break.

His ski trips: `providers/pip_trip.dart` works out from
Dates the bus rides (`ridesNear`), ski days, bus days and the snowy
look (`PipTrip.at`, a `PipTripNow` from `core/pip_adventure.dart`);
`PipLifeNotifier` gets the dates as a function, pauses his energy over
the rides (`PipEnergy.levelPausing`) and counts bus days' XP;
`PipLink.trip` tells his room. The brain's `PipActivity.riding` is
driven by `core/pip_bus.dart` (`PipBus`); skiing is `PipRun` with
`skiing` (slope things, bumps, falls, gear); `PipBrain.snowing` (a ski
day or a ski preview) decides the snow, the beanie and his gear's
snowbank. Previews (`previewAdventure`, `previewBus`) run their course
whatever his life says and stop with `stopPreviews`.

His energy and sleep: `core/pip_energy.dart` has the rules
as plain functions of the clock (`PipEnergy.usedBetween`, `levelAt`,
`emptyAt`, `segments`, `nextBattery`, `batteriesAt`: one every 5 h on
the clock, piling up while away; `pipShowAt` says what to show:
awake, fallAsleep, asleep, wakeUp, powerOff, off). Nothing runs in the
background: `PipLife` keeps his energy as a level at a moment, and the
battery due is collected when the app starts or comes back
(`HomeScreen`'s lifecycle) or when he's looked at. `PipRoom` reaches his
life through `PipLink` (`pipLinkProvider`): every second it asks what to
show, makes a change so with `PipBrain.show` (straight away instead of
the ground entrance, or with its animation; false while busy, tried
again), and tells it back (`shown`, so an animation isn't replayed); a
tap gives a battery (`giveBattery`, then `PipBrain.takeBattery`). Tests
override the link with `FakePipLink` unless they ask for the real one.
The brain's new activities all have their row in `mayStart`.
Asleep, the room counts taps instead (three within
`PipEnergy.wakeTapGap` of each other) and asks the life to wake him
(`PipLink.wake`: `mayWakeAt`, kept as `PipLife.wokenAt`, after which
`pipShowAt` says awake for a while); the brain stirs
(`PipAnimation.nightWake`, `PipActivity.stirring`) then wakes, and is
`drowsy` while `PipLink.drowsy` says.

Pip Home (`pages/hub/pip_home.dart`, `HubTool.pip`): its own `PipBrain`
(the menu's stays put) in a `PipRoom` with the menu's `pixel`
and half the page's `height`, and a `PageView` card (status, settings) drawn with
`PixelText` and `widgets/pip_portrait.dart` in `PipColours`' panel
colours, whatever the theme. `HubTool.lockable` and `clearable` keep it
out of page locks and Clear data; the Hub shows it once hatched, moving
tiles by their place in the whole stored order. The background switch is
the `pipBackground` preference: a background's id (`PipBackground.byId`; 1.5.0's on/off reads as Field).

## Notifications page (E3)

Settings per page (`models/notify_settings.dart`: `NotifyPage`,
`NotifyStyle` with private, colour and sound) live in `Preferences`, with
the planner's on/off and pause beside Medicine's and Backup's.
`ReminderPlanner` follows them: private pages plan without names (as a
locked section does), `withNotifySettings` drops the planner's while off
or paused and tints each page's reminders (`Reminder.colour` → Android's
notification colour). The history is `NotificationLog`
(`notifications.json`, this phone only): each plan is logged; what was
scheduled and whose time has come, today or yesterday, is the history
(Android doesn't tell an app which were shown). Sounds (E2):
`NotifySound` names a raw resource (`tool/make_notify_sounds.py`); the
scheduler gives each sound its own channel (Android fixes a channel's
sound), and `MainActivity` loads them to play when one is picked. A
tapped entry sets
`pendingTargetProvider`, as a tapped notification does. The page is
`pages/notifications/notifications.dart`, opened from the menu and, by
name (`AppRoutes.notifications`), from Medicine.

## Planner routines (P8)

A routine (`models/routine.dart`) is one stored item — times, weekdays,
from / until — never copies on days. `routines.json` holds the routines
and a `RoutineDay` per routine and day where something happened (ticked
off or skipped). A day's view is computed: its one-off tasks plus
`routinesOn(day, book)` (`providers/routines_provider.dart`), which
leaves out skipped routines.

Two kinds, two rules (P12): `PlannerNotifier` keeps tasks from
overlapping each other, `RoutinesNotifier` keeps routines from
overlapping each other on any day they could share; a task and a routine
may overlap. So at most one of each is at any moment, and the timeline
(`pages/planner/timeline.dart`) cuts each block into pieces
(`blockPieces`): full width alone, half width while the other kind is
there (task left, routine right). A block is one `SelectableCard` whose
`shape` (`_PiecesBorder`) is the union of its pieces, rounded on outer
corners only; the shape also limits where it takes taps. Free time is
time with neither; a task's room (`PlannerNotifier.roomFor` / `freeOn`)
only counts tasks, and the add sheet switches to the routines' room
while Repeat is on. A block moved to another day
(`PlannerNotifier.moveTask`) keeps its time if `freeOn` that day has it,
else takes `fitTime`'s nearest free time as long (the page says so first).

## The timeline's scale

`TimeScale` (`pages/planner/timeline.dart`) maps minutes to heights: an
hour is `hourHeight`, but every block gets at least `minBlockHeight` (a
touch target), so a short block stretches the stretch of the day it's in
(that hour is taller) instead of being squeezed. Everything on the
timeline (hour lines, free time, blocks and their pieces, reminders)
goes through the same scale.

## Planner reminders (P14)

A reminder (`models/planner_pin.dart`, "pin" in code) is a title at a time
on one day, with no end, kept in `pins.json` by `PinsNotifier`. It isn't
a block: it takes no time, so free time and the overlap rules ignore it,
and `PlannerTimeline` draws it last (`TimelinePin`), over everything, one
touch target high, cascading when two would cover each
other. Ticking it off deletes it (`remove` / `restore` for undo).
`planReminders` notifies at its time.

## Reminders (P10)

`planReminders` (`providers/reminders_provider.dart`) works out, purely
from tasks and routines, the reminders due in the next 14 days.
`ReminderPlanner` runs it again on every planner, routine or lock change
and when the app comes back, and hands the result to a
`ReminderScheduler` (`data/reminder_scheduler.dart`): on the phone,
flutter_local_notifications with exact alarms, which survive a restart;
in tests, a fake that records them. Scheduling everything anew each time
keeps it simple and keeps routines reminding indefinitely.

Medicine reminders (O13) come from `planMedicineReminders`
(`providers/medicine_alerts_provider.dart`) and go through the same
planner, merged with the planner's and capped together; it also runs on
medicine and medicine-setting changes. Each `Reminder` has a kind, and
each kind its own Android channel (`planner-reminders`,
`medicine-reminders`). A page's reminders leave out titles and names
only when its notifications are set private (a lock no longer
does).

## Years of medicine history

Marks are found through an index (`MedicineBook.markFor`), made once per
book (a book never changes; a new one comes with each change), so a
lookup stays quick with thousands of marks. The histories build their
days lazily (`SliverList.builder`), and opening a medicine's history at
a day scrolls there in steps until that day is built. `medicine.json`
grows by about 80 bytes a mark: ten years of three doses a day is about
a megabyte, written whole on each change, which is still quick.

## Tapping a notification

Each `Reminder` carries a target (`models/notification_target.dart`):
`planner|day|minutes` or `medicine`, as the notification's payload. The
scheduler reports taps (`opened`) and the notification that started the
app (`takeLaunch`); `notificationOpenerProvider` turns them into
`pendingTargetProvider`. The home screen closes pages on top and goes to
the section; the page itself (Planner, Hub) takes the target when it's
built, which a locked section's isn't, so a target waits until the
section is unlocked.

## Red dots (O13)

A Hub page can ask for attention with a red dot on its tile
(`hubToolDotProvider`, an exhaustive switch over `HubTool` in
`providers/hub_dots_provider.dart`); the Hub tab shows one when any page
does, even while the Hub is locked (it tells nothing of what's inside).
Medicine's dot is a dose due today and not marked, or yesterday's from
22:00 until 02:00 (`medicineDotProvider`).
Nothing changes in the data when a dose comes due, so the home screen
looks again every 30 seconds and when the app comes back.

## Pages as a system (O9)

The tab is the **Hub** throughout (`AppSection.hub`, `HubTool`,
`pages/hub/`). It was "Other" before (O11): `other` in a section lock or in
`layout.json` version 1 is still read as the Hub.

The Hub's pages are listed once, in `models/hub_tool.dart` (`HubTool`).
Each value's `name` is a stable id: it's what's stored, so a page is never
renamed there, only its label. Everything that lists pages reads them from
there, and a new page has to be added to a few exhaustive switches, so it
doesn't compile until it's complete:

- `pages/hub/tools.dart` — its icon and page;
- `providers/hub_dots_provider.dart` — whether its tile shows a red dot;
- `providers/section_data_provider.dart` — how many things it holds and
  how to clear them (Settings → Clear data lists the Hub page by page; a
  locked Hub is cleared page by page on a password reset).

Where pages go is `PageLayout` (`layout.json`, its own version): the
Hub's order as page ids. Unknown ids are dropped and pages missing from it are
added at the end, so a new page needs no change to stored data. It's a
setting, like the theme, so it isn't in backups. The quick-access menu,
sections in the Hub (O10) are meant to be more fields
of the layout and lists of the same ids, not a rework. Each page keeps its
data in its own file and, in backups, under its own key.


## Sounds

The app plays its own short sounds through Android's SoundPool
(`MainActivity.kt`, channel `the_app/sound`; `core/sound.dart`): the
counters' click, the medicine tracker's "taken" gulp, and the Placard's
inflating and pop (the inflating one is stopped when the finger lifts).
They're WAV files in `android/app/src/main/res/raw/`, generated by
`tool/make_done_sound.py` (the gulp: two low rising bloops) and
`tool/make_placard_sounds.py`. Played as game audio,
so they follow the media volume, the click at a third of full.

The weekly backup reminder (D9) lives in `Preferences` (`lastBackupAt`,
set by a saved export; `backupCountFrom`, the first start, while there's
none; `backupReminder`). `backupDueProvider` drives the dots: the home
screen hands it to every section's `MainAppBar` through `MenuDot` (an
inherited widget, so widgets/ stays free of providers) and re-reads it
with the medicine dot. `planBackupReminders` adds its notifications
(their own Android channel, `backup-reminders`) to the reminder plan; a
`BackupTarget` opens Backup on top of whatever is shown.

Reliability (E1): medicine doses due at the same moment are merged into
one reminder in `planMedicineReminders` (Android rate-limits exact
alarms that follow each other while idle). `withKeepGoing` caps the plan
at `maxReminders` and, when it would run on past what's planned, adds a
`ReminderKind.notice` the evening before the last one asking to open the
app. `notificationsAllowedProvider` (re-read on resume) shows Settings'
warning when notifications are blocked.

Failed saves (D6): each `JsonFileStore` keeps the document it couldn't
write and a `failing` flag; `AppStorage.saveFailing` is true while any
store fails, `retryFailed` writes the kept documents again (the home
screen calls it when the app comes back), and the home screen says when
saving starts failing and when it works again (`saveFailingProvider`).

Important medicines: `Medicine.important` (medicine.json v4,
backup v14). The red dot (`doseDue`) counts only important medicines.
Ticking one's dose goes through `showHoldToTake` (`pages/hub/
hold_to_take.dart`): a 5-second `AnimationController` drives a painted
glass, the native `fill` sound (`tool/make_fill_sound.py`) and haptic
ticks; letting go reverses it.

Pip, the mascot: `widgets/pip.dart` draws him standing (his
room's idle frame, `widgets/pip_sprites.dart`), each grid pixel snapped
to whole device pixels, in his own colours; the menu's header shows him.
The launcher icon (`tool/make_icon.py`) holds a copy of the same frame
and colours; `test/widgets/pip_sprites_test.dart` keeps them equal, so
after changing his look, update the tool's `SPRITE` and run it.

Pip's room: `core/pip_brain.dart` is his behaviour, plain
Dart (spawning, standing, walking; where he is, his frame, squash and
stretch), stepped with the time gone by and a `Random` (seeded in
tests). `widgets/pip_room.dart` draws the field and his frames
(`widgets/pip_sprites.dart`: a 20 x 19 grid composed from head, a
14 x 9 screen with his face, and legs) with a `Ticker` while
the menu is open; `pipBrainProvider` keeps one brain for the app's run,
so he spawns only the first time. `pipAnimatesProvider` is off in tests
(an endless animation never settles) except Pip's own.

Stuck Shift: Flutter's text fields extend the selection on a
tap while Shift is held, and some phone keyboards leave Shift "held".
`app/stuck_shift.dart` wraps the app's pointer input (installed in
`main`): a touch going down first sends a synthetic key-up for a held
Shift.

More formats (N17): `markdownRuns` also reads inline code,
highlights, quotes, dividers and ``` blocks (a block's lines are code,
nothing else). Drawn by `MarkdownEditingController` as styles, and by
`RenderCheckboxBoxes` around the text: code panels under it, quote bars
and divider lines over it (the `>` and `---` keep their characters,
unseen, so positions never move). The format bar's edits are pure
functions in `core/markdown.dart` (`toggleWrap`, `toggleLines`,
`cycleHeading`, `toggleCodeBlock`, `insertDivider`) returning the new text
and selection; `widgets/format_bar.dart` is the row, in `BottomActions`'
`bar` slot.

## Date pickers

Every date is picked with `widgets/date_pick.dart`'s `pickDate`, not
`showDatePicker` directly: it opens on the day set, or with none on
today (the nearest day allowed if today isn't), today marked. A new
subscription's default day isn't "set" until picked.

## Save or Discard

Pages saved as they're typed (Subscription, Date, Meal) sit in a
`DiscardScope`: with the item changed since the page opened (the store's
copy against the one read then), back asks Save / Discard
(`showSaveChangesDialog`, as a note); Discard puts the original back,
or deletes a new one.

## Letting a field go

`MaterialApp.builder` wraps every route in a translucent `GestureDetector`
(excluded from semantics) whose tap unfocuses the primary focus: a tap on
nothing (not a field, button, row or chip, which win the gesture arena)
lets the field being typed in go, on every page, sheet and dialog.

## Text fields

Every `TextField` / `TextFormField` takes `selectionControls: lowHandles`
(`widgets/low_handles.dart`): finger-sized handles reaching away from
the text, so a tap on the text doesn't grab one. Notes
and a recipe's method use `FormatBarSelectionControls`, built on it. The
architecture test fails on a field without `selectionControls`.

## Spotify in the morning

`models/morning_music.dart` (on, minutes, weekdays, volume) lives in
`Preferences.morningMusic`; the Spotify page (`pages/hub/spotify.dart`)
edits it. `providers/morning_music_provider.dart` sends it to Android
through `data/morning_music_alarm.dart` (`the_app/morning_music`) when
the app starts and on every change. On Android, `MorningMusic.kt` keeps
it in SharedPreferences and sets an exact alarm for the next time; its
receiver sets `STREAM_MUSIC`'s volume, dispatches the media play key to
whatever had the music last, and sets the next alarm, so it runs with
the app closed; after a restart or an update the same receiver sets it
again.

## People

`models/people.dart`: `Person` (a `PersonDate` birthday, which may be
a year alone, deceased with `diedOn`, highlighted, note, the box's middle `x`/`y` in board units,
`dateId` its birthday's date), `Relation` (`parent` from → to, `partner`
maybe `former`, `sibling`, `other` with a `label`), `PeopleBook` with the
rules (`whyNot`, `isAncestor`, `familyOf` over family relations) and the
`BoardView`. `models/people_layout.dart`: `BoardSizes`, `generations`
(a bounded fix-point: a child below its parents, partners and siblings
level, a root parent just above), `tidyLayout` (a drag moves
only the one dragged; `familyPull` is gone). `PeopleNotifier` keeps a person's
birthday in step with a `DateEntry` whose `personId` is theirs (Dates
locks its title, day, year and type; Clear data of People removes
them). `pages/hub/people_board.dart` draws boxes as positioned widgets
over a `CustomPainter` of lines, all in board units under one view
(centre, zoom); one `GestureDetector` hit-tests boxes itself (a tap, a
drag from where the finger went down, pan and pinch), and a ticker that
stops when settled glides people and the view and draws new lines in.
Faces: `widgets/people_sprites.dart` (grids) and `people_avatar.dart`
(colours in `PeopleColours`).

`PeopleBook.mainId` / `highlightFamily` (`familyShown`). The
board starts a person drag only from a gesture whose single finger just
went down (a Listener counts pointers), so a pinch's remaining finger
pans; a box's content is sized by the zoom (text up to 2.2× zoomed out,
the face in a `FittedBox` giving way). The panel snapshots the
`PeopleBook` and `DateBook` at Edit and puts both back on Discard (the
view kept). The note is written on `pages/hub/person_note_page.dart` (a
`MarkdownEditingController`, the format bar, `DiscardScope`) and shown
read-only with `CheckboxBoxes`; `Preferences.hidePeopleNotes` hides it.

The ticker moves each person on a damped spring (stiffness
170, damping 15, four sub-steps a frame) instead of an exponential
glide; held people's speed is measured from frame to frame, and a
smoothed speed squashes the box (`_squash`, a `Transform` stretching up
to 14% along the motion). Dropped positions are held in `_landing`
until the new `PeopleBook` arrives. The zoom handle sits over the
board, outside its gesture detector, so it never competes with pan and
pinch.

The box's text scales by `clamp(1/zoom, 1, 1.6)`, one line
past 1.3; the face is a fixed 78 in a `Flexible` `FittedBox`, so it
gives way only when the text needs the room; the star is stacked on the
box, not the face.

Names keep two lines, their style shrunk by `_fitWords`
(a `TextPainter` measuring the longest word) to fit the box's width. A
double tap held and moved zooms: the board's `Listener` remembers the
last quick tap (its event time and place); a finger down within 300 ms
and 40 px of it marks a quick zoom, which the scale handlers turn into
zoom by the vertical move, the tapped spot held still.

`Person.inDates` (JSON `inDates`, written only when false):
`_syncDate` keeps a date in Dates only for a birthday shown there.
`takeBirthday` copies a Dates birthday's day, month and year into the
person (the original untouched); their own date follows from `save`.

## Pip's quests

`core/pip_quest.dart` holds the rules: `PipQuest` (the quest hours,
`windowsBetween`, `finishAt`) and `Quests.house`, a `QuestScript` built
once from `housePieces`: the pieces taken in turn, the next
one that's ready (each block resting on what `supportsOf` says it needs
built); a small load (`carry`) or a few panes (`glassAtOnce`) when its
materials are short, then up to `blocksAtOnce` of it. A step has minutes, what it
takes when it starts and what it gives when done; `QuestScript.at`
finds the step for a number of work minutes by binary search over the
steps' start minutes and derives the inventory and what's built from the
steps before it. Nothing else is stored: `PipLife` keeps the quest's id,
its start, its work minutes and the moment they're counted to, and the
finished quests (`pip.json` v4). `PipLifeNotifier._settleQuest` runs at
the start of `_settle` (so before any energy change): over each quest
window since the last count it finds, by binary search, the first
minute he's out of energy (his level only falls between changes), and
leaves out five-minute chunks spent away on a ski trip.

While he's at his work's places the brain doesn't hold him
inside the room (`_placed`): the views put him where he is, walking
off an edge or in from one. Its own clock rolls on past the step his
life last said (`_scriptView`), and joining or getting back to work it
walks him to where the work is now (`arriving`). `pip_no_cuts_test`
checks the whole thing frame by frame over random lives.

`core/pip_house.dart` (`PipHouse.of(QuestAt)`: each piece's
amount up, the house's measures in its own pixels, where he stands to
work on a piece) and `widgets/pip_house_art.dart` (`PipHouseArt`, drawn
through a `dot` callback so the room and the framed picture share it).
Pip Home's quest card and inventory read `PipLifeNotifier.questAt`.

`core/pip_quest_scene.dart` turns a `QuestAt` and the seconds
into its step into a `QuestView` (the place, his spot and lift, pose,
flying materials, puffs, the tree's fall), a pure function of the clock.
`PipLink.questNow` hands it to his room each second; `PipBrain.quest`
puts him in `PipActivity.questing` and `_placeQuest` keeps him at the
view's spot (a camera, `questCamera`, for a room narrower than the house
area). `widgets/pip_quest_paint.dart` draws the place before his props.
`PipBrain.hat` gives the rain hat at work in the wet.

His home. `PipLink.homeNow` (his house built, not
`PipQuest.fieldTimeAt`); the room passes `brain.home(...)` only when
he's not out, on his trip or at work. At home `PipBrain` keeps his x
between `homeLeft` and `homeRight` (`_minX`/`_maxX`), picks
`_maybeHomeEvent` instead of his field's events, refuses `fieldOnly`
animations, enters through the floor, and places the station by a wall
(`_placeStation`). `homeView` is a standing `QuestView` of the finished
house, so the room draws it as it does at work; after the house the
room moves `groundTop` up by `PipHouse.onFloor` for his own things (the
station, a battery, his words, him), back down after, and clips the
weather to outside `_houseShape`.

The menu's `PipRoom` is disposed with the menu while its
brain lives on (a provider), frozen mid-doing. A room's first check on a
brain it had left (`leftAt` set) runs `_finish` (as a still room does)
before the quest, adventure or trip is asked about.

## Converter

`core/units.dart`: `UnitPair` (two units and a conversion each way;
`scaled` for a plain factor), `unitGroups`, `parseAmount` (comma or
point) and `formatAmount` (three decimals at most). The page
(`pages/hub/converter.dart`) holds two controllers per pair in its
state, nothing in a provider or storage, so leaving it forgets them;
`HubTool.converter` is neither lockable nor clearable.

## Packing lists

`models/packing.dart`: a `PackingBook` holds the default sections (what
a new list starts with) and the lists; a `PackingList` its own sections
(at least one) and its things, each with a section id, a count
and whether it's packed. `grouped` shows a list by its sections, every
one (a thing whose section is gone falls under the last); `moved` is
edit mode's drag over the rows (headings and things), the thing taking
the heading above where it lands; `sectionMovedTo` (a heading dragged) and
`withoutSection` (its things with it). `providers/packing_provider.dart`
saves the book to `packing.json` (v2; v1's lists get the shared sections
as their own) and does the rest (a new list's `draft`, kept on its
first `save`, ticks, Reset, Copy list with the sections picked, the
default sections). Pages: `pages/hub/packing.dart` (the lists),
`packing_list.dart` (a list's view and edit modes; edits saved as made,
Back asks Save or Discard), `packing_sections.dart` (default sections)
and `packing_copy_sheet.dart`. Backups carry the book (`packing`,
version 31).

## The phone's bars and orientation

`core/system_ui.dart` (`AppSystemUi`) is the only place that calls
`SystemChrome` for the system bars or orientation (an architecture test
enforces it). The app's own is the phone's bars shown, any way up
(`restore`); a page that changes them puts that back as it goes, so it
can't change how the pages after it are laid out.

## A first look catches him up

`PipRoom._check` has one rule for what's seen: a first look (the room
opened, or the app brought back, `didChangeAppLifecycleState`) shows
him as his life is, not how he got there. It applies the show, runs
whatever that started to its end (`_finish`), applies where his life
has him (`place(animate: false)`: home, plugged in, the bus, out, his
work) and finishes again, all before the first frame. From then on what
happens is watched and animates. `pip_opened_out_test.dart` checks every
combination.

## Reordering lists

Every reorderable list uses `widgets/smooth_reorderable_list.dart`
(`SmoothSliverReorderableList`, `SmoothDragStartListener`), a copy of
Flutter 3.29's `SliverReorderableList` under its BSD licence, changed in
three places:

- The rows making room follow their target offset as a critically damped
  spring, all driven by one ticker on the list, so a gap that moves again
  mid-way is taken up from the current speed instead of restarting a
  fixed animation.
- A drop completes (and calls `onReorder`) only once those rows have
  settled, so the dropped row and its neighbours never jump at the end.
- Auto-scrolling is its own: up while the dragged row is inside a band at
  the top (`autoScrollZone`, 28% of the list's height by default), faster
  the deeper; a row picked up inside the band scrolls only at the edge
  until it has been below the band; down at the bottom edge.

`test/widgets/smooth_reorder_test.dart` checks the motion frame by frame
and the scrolling.
