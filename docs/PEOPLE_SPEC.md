# People — spec

Built in 1.43.0 (v2 item 4): the people you know as **floating
boxes on a zoomable board**, with **relations** that make a **family
tree**, laid out like Pip Home (the picture on top, the controls below).
**Required** marks a requirement, **Decided** an answer to a
question, **Proposed** what was filled in; what's still open is in
section 9.

## 1. The page (a Hub page, "People")

- **Required:** like Pip Home: the **board** fills the top half of the
  screen, the **panel** sits below it.
- **Required:** with nobody selected, the panel is hidden but for **a small
  bar with Add**. Selecting a person opens the panel with their info.
- **Proposed:** the bar shows how many people there are ("23 people") and,
  beside Add, **Find** (a search by name that centres on the match) and
  **Tidy** (section 5.4). The panel slides up and down (animated), and the
  board grows into the space it leaves.
- **Proposed:** like the other Hub pages: **lockable**, in **Clear data**,
  in backups and in *Restore part of a backup*; stored in `people.json`.
- Empty: the board shows the usual empty state ("No people yet") above the
  Add bar.

## 2. A person

| Field | Notes |
|---|---|
| **Name** | **Required:** the full name. **Changed (2.19.0):** needed only if no date of birth or death is known; without one they're shown as *Unnamed*. |
| **Birthday** | **Required:** day, month, and the year if known; or the year alone (2.19.0). Tied to Dates (section 6). |
| **Gender** | **Required:** shown as blue or pink. **Decided:** male or female, picked when adding. |
| **Deceased** | **Required:** a person can be marked deceased. **Decided:** with the date of death (the year at least); the age stops there ("lived to 84"; "about 84" if only a year is known of either date). |
| **Highlighted** | **Required:** important people stand out (section 4.2). |
| **Note** | **Required:** free text; shown in the panel, never on the board. |
| **Relations** | **Required:** to other people (section 5). |
| **Position** | **Required:** where the box sits on the board, remembered. |

- **Proposed:** a new person is placed at the middle of what the board
  shows, nudged so it doesn't cover anyone.

## 3. The panel (below the board)

- **Required:** selecting a person shows their **info**: name, birthday and
  age, gender, deceased, highlighted, relations, note.
- **Required:** an **Edit** button turns it into fields to change them.
- **Proposed:** in view, each relation is a row ("Mother: Ana Petrović");
  tapping it selects and centres that person. **Edit** shows the fields,
  **Add relation**, each relation with × to remove it, and **Delete
  person** at the end (it asks first; the person's linked birthday is
  removed from Dates with them, section 6). Changes save as you go, like
  a recipe, with **Done** to leave edit mode.
- **Proposed:** a tap on the empty board deselects (the panel goes down),
  as does Back.

## 4. The board

### 4.1 Moving around

- **Required:** **zoomable**: pinch to zoom, drag the empty board to pan.
- **Required:** **touch and drag a person** to move them; the new position is
  remembered.
- **Required:** **tapping a person centres on them** (animated) and opens the
  panel.
- **Required:** **animated**: people glide to their new places when rearranged,
  and a new relation's line draws itself in.
- **Proposed:** zoom from about a quarter of the size to twice the size;
  the view (where you were and how close) is remembered between visits.

### 4.2 A person's box

- **Required:** an **avatar by age** (worked out from the birthday, so it
  changes by itself):

  | Avatar | Age |
  |---|---|
  | Baby | 0–2 |
  | Kid | 3–12 |
  | Teen | 13–19 |
  | Adult | 20–39 |
  | Older adult | 40–59 |
  | Older | 60–79 |
  | Old | 80+ |

  **Proposed:** pixel-art faces in Pip's style, one per age and gender (7 ×
  2); no birth year: the adult face.
  **Decided:** drafts first, to pick from, as with Pip.
- **Required:** the box shows the person's info **except the note**.
  **Proposed:** the name, and under it the age or "b. 1958", plus a small
  cake on their birthday.
- **Required:** **gender as blue or pink** (proposed: the border and the
  avatar's backdrop).
- **Required:** **highlighted** people stand out; the others have a plain
  greyish border and muted text. **Proposed:** highlighted people get a
  thicker border in their colour, full-strength text and a slightly bigger
  box.
- **Proposed:** **deceased** people are shown greyed, with a small cross
  (✝) by the name and their years ("1931–2015").
- **Proposed:** the selected person has the accent ring.

## 5. Relations and the family tree

### 5.1 Adding one

- **Required:** **Add relation**, then **pick another person**; the two get
  connected on the board, with the line drawing in.
- **Proposed:** the picker is a searchable list of the others, then the
  kind:
  - **Parent** / **Child** (one relation, seen from either side);
  - **Partner** (married or not; **proposed:** with "former" as an option,
  drawn dashed);
  - **Sibling** (only needed when no parents are entered; siblings who
  share a parent are worked out from that);
  - **Other** (friend, colleague...: a thin plain line with an optional
  word on it, e.g. "Godfather").
- **Proposed:** a relation that makes no sense is refused with a reason
  (someone their own parent, more than two parents, a loop of parents).

### 5.2 How lines are drawn (requested: one line for both parents)

- **Partners**: a short horizontal line between them, side by side.
- **Children of a couple**: **one** line drops from the middle of the
  partners' line to a horizontal bar, and each child hangs from that bar,
  instead of a line from each parent to each child.
- **Children of one parent** (the other not entered): the line drops from
  that parent.
- **Siblings** without parents entered: a bar over them, with no line up.
- **Other** relations: a thin straight line, with its word in the middle.
- **Proposed:** lines are drawn at right angles (down, across, down), so a
  family reads like a classic tree.

### 5.3 Sticking together (requested: "when moved they stick together")

- **Decided:** connected people stick together **elastically**: a small
  drag moves only the person dragged (their relatives barely shift), so
  you can fine-tune; drag them far and their family follows, keeping
  its shape around them. **Proposed:** a pull that grows with the
  distance (nothing under about one box width, the whole family past
  about three); partners are pulled hardest, so they stay side by side.
  Other relations never pull anyone.
- **Proposed:** while you drag, the lines follow live, so you can see the
  tree hold together.

### 5.4 Keeping it readable (requested: "stable", "a good overview")

- **Decided:** a **Tidy** button, which first **warns** that it will
  move everyone ("Tidy moves everyone into a default layout; your own
  placing is lost." Tidy / Cancel). It lays everyone out as a tree:
  generations in rows (parents above children), partners side by side,
  children in birth order under their parents' line, spaced so no lines
  cross where that can be helped. Everyone glides to their new place
  (animated), and Tidy can be undone (a toast with Undo). People with
  no family relations are set in a grid beside the trees.
- **Proposed:** nothing moves by itself except during Tidy or a drag;
  people you placed stay where you put them. When a relation is added,
  only the newly linked person is moved next to the other, if they're far
  apart.

## 6. Birthdays and Dates

- **Required:** when **creating** a person, a button lets you **pick a birthday
  from the Dates page**: the person takes it over, so the original date
  isn't left as a separate entry ("we kill the original").
  **Changed:** the pages stay separate: picking one only copies
  its day, month and year; the original stays in Dates, and the person's
  birthday is projected as its own date.
- **Required:** a per-person switch, **Show in Dates**, on by
  default: off, the birthday stays in People only (no date, no reminders).
- **Required:** a birthday typed in **by hand is added to Dates** as a birthday.
- **Required:** in Dates, **those dates show a small People icon**, and
  **can't be deleted there** (they go when the person is deleted, or when
  their birthday is cleared).
- **Decided:** in Dates, a linked birthday's **reminders and note** can be
  edited, as with any date; its **title, day, month, year, type and
  yearly** can't: they come from the person (the title is their name) and
  show a line saying "From People: edit it there". So there's one
  birthday, and People is where it's changed.
- **Decided (2.19.0):** a birthday that's a year alone isn't in Dates; making
  a full one a year alone takes it out, asked first.
- **Proposed:** a deceased person's birthday stays in Dates (the icon
  greyed), unless it's removed from the person.

## 7. Data

- **Proposed:** `people.json` (version 2: a date may be `{year}` alone, a
  name empty): each person
  `{id, name, birthday: {day, month, year?}, gender, deceased, diedOn?,
  highlighted, note, x, y, dateId?}`, the relations as their own list
  `{id, kind, from, to, former?, label?}` (one entry per relation, never
  doubled), and the board's last view `{x, y, zoom}`.
- **Proposed:** Dates entries get an optional `personId`: the People icon,
  and the reason they can't be deleted.
- **Proposed:** a backup version bump with frozen fixtures, as for every new
  store; a backup from before People leaves them be.
- **Decided (2.13.0):** *Import* and *Export* are the last options, under
  *Tidy*. Export copies the people picked as text (`the-app/people`,
  version 1), their main data only (no notes): each with a number of its
  own (not its id), the relations between those picked, and their places
  from the group's top left.
  Import opens a field to paste into; the people in the text are listed
  (one by a name already here unpicked), and those picked are added as
  new people to the right of everyone (or where the board looks, if it's
  empty), as they stood, with the relations between them that are still
  allowed. Birthdays go to Dates as for anyone added.

## 8. Not in the first version (proposed)

- Photos as avatars.
- More than one family tree view (e.g. a list view); Find covers looking
  people up.
- Pip on the board.

## 9. Decided, and still open

Decided: sticking together is elastic (5.3); Tidy, with a
warning first (5.4); linked birthdays edited in Dates for reminders and
note only (6); a date of death (2); gender male or female (2); pixel-art
avatars with drafts first (4.2); the page is called **People**.

Relation kinds (5.1) decided as proposed: Parent / Child, Partner (with
"former", dashed), Sibling (only when no parents are entered) and Other
(a thin line with an optional word). Nothing is open but the avatars: drafts in
`docs/people_avatar_drafts.png`.
