# Heart (blood pressure and pulse): spec

A Hub page that keeps blood pressure and pulse readings, with when they
were taken, and shows how they're going: the latest ones, a colour-coded
calendar and graphs.

Status: **built** (2.15.0 to 2.17.0; section 11). *Required* was asked for;
*Proposed* is a suggestion, open to change; *Decided* was a question, now
answered (section 10).

## 1. A measurement

| Field | Notes |
|---|---|
| **Blood pressure** | Upper (systolic) and lower (diastolic), mmHg. Both or neither: one alone says little. |
| **Pulse** | Beats a minute. |
| **Palpitations** | A check: felt or not. |
| **Note** | Any text. |
| **When** | Date and time, to the minute; now by default. |

- **Required:** at least one of blood pressure and pulse. Palpitations or
  a note alone don't make a measurement.
- **Proposed:** what's accepted: upper 50 to 300, lower 20 to 200 and
  below the upper, pulse 20 to 300. Anything else is said under its field
  and isn't saved. No time in the future, but for what rounding gives
  (section 5: at most 15 minutes ahead).

## 2. Colours

The colour is for reading the numbers at a glance; it isn't a diagnosis.
A measurement's blood pressure and its pulse each have their own colour.

**Blood pressure (decided: the American bands, AHA/ACC).** The worse of
the two numbers decides.

| Band | Upper | | Lower | Colour |
|---|---|---|---|---|
| Low | under 90 | or | under 60 | blue |
| Normal | under 120 | and | under 80 | green |
| Elevated | 120 to 129 | and | under 80 | yellow |
| High, stage 1 | 130 to 139 | or | 80 to 89 | orange |
| High, stage 2 | 140 and up | or | 90 and up | red |

- If one number is low and the other is elevated or high, the higher band
  decides. (Low isn't one of the guideline's bands: proposed.)
- **Proposed:** over 180 or over 120, the measurement also says: "Very
  high. Rest a few minutes and measure again. If it stays this high, call
  a doctor; with chest pain, shortness of breath, weakness, numbness, or
  trouble seeing or speaking, call emergency services." Shown on the
  form and on the measurement, never as a dialog in the way.

**Pulse at rest (proposed).**

| Band | Beats a minute | Colour |
|---|---|---|
| Low | under 50 | blue |
| Good | 50 to 100 | green |
| Raised | 101 to 120 | orange |
| High | over 120 | red |

- A band is always named as well as coloured, so it can be read without
  telling the colours apart.
- The limits' sources: the 2025 AHA/ACC blood pressure guideline; low,
  under 90/60, the NHLBI's definition; the pulse's normal 50 to 100, the
  2018 ACC/AHA/HRS bradycardia guideline. 101 to 120 as its own band is
  this page's.

## 3. The page (Hub → Heart)

- **The banner, on top (decided: the last 7 days, not the last
  measurement, which the days under it show anyway).**
  - The 7 days' average blood pressure and pulse, large, each with its
    band, and how it moved from the 7 days before (the blood pressure by
    its upper number; nothing measured then: not shown).
  - A circle for each of the 7 days in its worst measurement's colour,
    empty if not measured, with a dot for palpitations; how many times
    they were felt.
  - The last measurement in a line, with how long ago; a tap opens it.
  - Blood pressure or pulse not measured in these days: its latest one
    instead, with when.
- **Stats (required):** a button on the banner opens it into the full
  stats (section 4) in the same place; the same button, or back, closes it.
- **The days (required):** under the banner, a card per day with
  measurements, newest first: *Today*, *Yesterday*, then the date. Each
  measurement is a row: the time, blood pressure, pulse (each in its
  colour), a mark for palpitations and one for a note. Tapping a row opens
  it. Days are built as they scroll into view.
- **Two buttons (required):** **+** (a new measurement) and **History**.
- Empty: a hint ("Add a reading to start keeping track").

## 4. Stats

- **What's shown:** a switch between *Blood pressure* and *Pulse*, for the
  calendar and the graph alike.
- **Calendar (required):** a month as in Medicine (Monday first, older
  months to the left), each day in its colour, a dot on days with
  palpitations. A day with several measurements takes its
  worst one's colour. Tapping a day lists its measurements under it.
- **Graph (required):** over 7 days, 30 days, 3 months, a year or all.
  Blood pressure as a bar from lower to upper in its band's colour, pulse
  as a line. Faint behind: pulse's bands; for blood pressure, whose bands
  go by both numbers, where each number is normal. Each measurement up to
  30 days; the day's average over 3 months, the week's over a year, the
  month's over more than two years. Tapping or sliding says the nearest
  point's numbers.
- **Numbers** for the same period: average, lowest and highest;
  how many measurements were in each band, as one coloured strip; morning
  (before 12:00) against evening (from 18:00).
- Drawn in the app, with no new dependency.

## 5. The form (new, and editing)

- **Required:** the same rules as the app's other forms: saved as it's
  filled in once it holds a blood pressure or a pulse, back asks *Save* or
  *Discard* after changes, leaving any other way keeps it; a new one with
  neither is dropped. **Proposed:** with only one of the two blood
  pressure numbers in, back says that the other is missing rather than
  dropping it silently (likewise a number out of range, or a note with no
  numbers); a number being typed again leaves what was saved.
- Upper, lower and pulse side by side with a number keyboard; a full
  number moves on to the next field; backspace in an empty one goes back to
  the one before, deleting nothing yet (2.18.0). Then palpitations, the note, and when.
- **When (required):** now by default; the date and the time can each be
  changed. **Round** takes the time to the nearest half hour (13:13 to
  13:00, 13:20 to 13:30, 15:36 to 15:30; halfway goes up, and past
  midnight the date moves too); tapped again, back to the exact time. A
  measurement rounded a little ahead of now reads *Just now*.
- **The pulse, shown (required):** once it's in, a heart beats at that
  speed, in its band's colour.
- **The blood pressure, shown (required; decided):** a
  round **cuff gauge**: its needle pumps up past the upper number, then
  sinks, ticking with the heartbeat between the upper and the lower
  number, as in a real reading; the stretch between them stays lit in the
  band's colour. A tap plays it again; a measurement opened later shows
  it as read.
- With the phone's animations off, both are still pictures. They stop when
  the page isn't in view.

## 6. A measurement's page

- **Required:** tapping a measurement anywhere (the days, History, the
  stats) opens it: the same form, filled in, with **Delete** at the end
  (asked first, with Undo).

## 7. History

- **Required:** every measurement, newest first; tapping one opens it.
- **Proposed**, so that it isn't the main page's list again: one compact
  row each under month headings, with a filter: *All*, *Blood pressure*,
  *Pulse*, *Palpitations*, *With a note*.
- **Required** (2.18.0): holding one picks it, then taps pick more;
  Select all (those shown) and Delete (asked first, with Undo) at the
  bottom. Filtering drops the hidden ones from the picked.

## 8. Data

- `heart.json` (version 1): a list of
  `{id, at, systolic?, diastolic?, pulse?, palpitations, note}`. Bands are
  worked out when shown, never stored, so changing them recolours
  everything. `at` is the local date and time, as read on the clock.
- As every Hub page: a lock of its own, Clear data, backups (version 35,
  with frozen fixtures; an older backup leaves the page as it is), and
  *Restore part of a backup*.

## 9. Not in the first version (proposed)

- Reminders to measure (decided: not now).
- A summary to show or send to a doctor (a PDF or text).
- Reading from a Bluetooth monitor, or Health Connect.
- Marking a measurement as after exercise, or which arm.
- Medicine doses on the graph.

## 10. Decided

1. The blood pressure bands: American.
2. Rounding: to the nearest half hour.
3. Reminders to measure: not in the first version.
4. The blood pressure visual: the cuff gauge.

## 11. Build order

Each step complete and released on its own, with tests:

1. (2.15.0) The model, storage, bands, backups, lock and Clear data; the page with
   its banner and days (the banner's stats button comes with step 3); the form; a measurement's page; History.
2. (2.16.0) The beating heart and the blood pressure visual.
3. (2.17.0) Stats: the calendar, the graph and the numbers.
