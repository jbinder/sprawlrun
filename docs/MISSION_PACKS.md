# Mission pack format

A mission pack is a single JSON file. The campaign that ships with the app —
`assets/missions/sprawl_prime.json`, and the second, `null_tide.json` — use
exactly the same format as anything
you add later, so it doubles as a worked example.

## Where packs are loaded from

1. **Bundled**: every path listed in `MissionRepository.bundledPacks`
   (`lib/data/mission_repository.dart`) and declared under `assets:` in
   `pubspec.yaml`.
2. **Imported**: **RIG → Mission packs → Import pack** opens the system
   file picker. No rebuild, no app update, no storage permission.

An imported pack is stored under its own `id`, so importing a revised version
replaces the old one — that is the edit-and-reload loop while writing a pack.
A pack whose `id` matches a bundled pack replaces that too, which is how you
patch shipped content; removing it brings the shipped version back. Removing a
pack never touches progress, which is recorded by mission id, so importing it
again picks up where the runner left off.

The `id` may only use letters, digits, `-` and `_`, since it becomes the file
name. A file that is not a pack, has no missions, or repeats a mission id is
refused at import with the reason, and nothing is stored. A pack that imports
but later fails to load is skipped, with the error listed in Settings.

## Shape

```jsonc
{
  "id": "sprawl_prime",              // stable; used for replacement
  "title": "SPRAWL PRIME",
  "tagline": "Ten runs through the BAMA corridor.",
  "author": "Your name",             // optional; shown with the pack, never translated
  "language": "es",                  // optional; the language it is written in, "en" if left out
  "season": "samhain",               // optional; see below
  "theme": "glacier",                // optional; see below
  "voices": { /* Voices */ },        // optional; how the characters sound
  "missions": [ /* Mission */ ]
}
```

`language` is the language the pack is written in, as a two-letter code:
`"es"`, `"fr"`. Its lines are spoken by an offline voice of that language
when the phone has one, each speaker keeping their own pitch and pace, and by
the speech engine's default voice when it has none, which the briefing
warns about. Leave it out for a pack in
English. Without it a pack written in another language is read by an English
voice, which mangles every word. It does not change the app's interface
language, so the intel notice and split readouts stay in whatever language
the runner picked.

`season` makes a pack a seasonal event. It is offered only while that season
is in force — `samhain` runs from 10 October to 2 November, `rauhnacht` from
1 December to 6 January — and only if the
runner has seasonal events switched on; outside it the pack is hidden, but
progress through it is kept and carries on the next year. While it is hidden
nothing changes for a run already recorded against it. A seasonal pack's
`signals` cut in on whichever campaign the runner is playing rather than
replacing it. A season the app does not know is never in force, so a pack naming one imports but is never offered; `campaign_test` checks the id. Leave the field out
for an ordinary campaign. The shipped examples are `assets/missions/samhain.json`
and `assets/missions/rauhnacht.json`.

`theme` dresses the app in the pack's own colours while it is the selected
pack. It takes one of two forms:

- **A theme id**, such as `"glacier"`: one of the themes in
  [docs/THEMES.md](THEMES.md). NEON and the themes in `assets/themes/` are on
  every phone. An id the phone does not have — someone else's imported theme,
  say — brings no colours, and the pack plays in the runner's own.
- **A whole theme**: the contents of a theme file, `id`, `name` and all
  fourteen `colours`, as an object. It has to pass the same readability rules
  as an imported theme, and an import that fails them is refused with the
  reason. It is not added to the theme picker; it exists only while the pack
  is selected.

A season in force wears its colours over the pack's, and the runner can turn
pack colours off in **Settings → Identity → Pack colours**, which keeps their
own theme on every pack. Leave the field out and the pack plays in whatever
the runner picked. `campaign_test` holds a shipped pack to the themes that
ship with the app.

### Voices

`voices` describes how the pack's characters sound, by speaker. Nothing in it
names a speech engine or a voice: phones have very different voices, so a
character is described by gender, pitch and pace, and the app fits that to
whatever engine the runner has. Every field is optional, and so is the block.

```jsonc
"voices": {
  "KESTREL": { "gender": "female", "pitch": 0.91, "pace": 1.0, "colour": "amber" },
  "ECHO":    { "gender": "neutral", "pitch": "high", "pace": "fast",
               "accent": "gb", "say": "Ekko", "colour": "cyan" }
}
```

| Field    | Takes | Left out |
|----------|-------|----------|
| `gender` | `female`, `male` or `neutral` | `neutral` |
| `pitch`  | `very low`, `low`, `normal`, `high`, `very high`, or a number from 0.5 to 2 | `normal` (1) |
| `pace`   | `very slow`, `slow`, `normal`, `fast`, `very fast`, or a number from 0.5 to 2 | `normal` (1) |
| `accent` | a two-letter region, such as `gb`, `us`, `au` or `in` | no preference |
| `say`    | the name as it should be spoken | the name |
| `colour` | `amber`, `cyan`, `magenta`, `green`, `red`, `ink` or `dim` | `ink` |

- **`gender`** picks one of the phone's voices of that gender, where the
  engine tells its voices apart; a `neutral` character takes any. With too few
  voices, pitch is pushed apart by gender instead.
- **`pitch` and `pace`** take a word or a number, whichever is easier. The
  words stand for 0.6, 0.8, 1, 1.2 and 1.4 (pitch) and 0.75, 0.87, 1, 1.15
  and 1.3 (pace), where 1 is the voice's natural sound; a number gives finer
  steps. Pace is relative to the speech rate the runner set. On engines that
  sound strained far from natural, the app eases both back towards 1.
- **`accent`** prefers a voice from that region where the phone has one, and
  is ignored where it has none.
- **`say`** is used where the app itself says the name: "Incoming: …" before a
  transmission, and the voice check in Settings. Spell it the way the speech
  engine should read it; the screen still shows the speaker as written.
- **`colour`** is the speaker's colour on the run screen. It names a colour of
  the palette rather than a code, so every theme and season keeps it readable.

Characters are given the phone's voices in the order the block lists them, so
put the ones who talk most first. Within a pack, each character it describes
gets a voice of their own, and not SYSTEM's, while the phone has enough; a
character who appears in another pack keeps the voice they had there where it
is free.

A line is voiced as **its own pack** describes its speaker. A speaker the pack
does not describe borrows another pack's description of that name — the
shipped packs' first — so a pack can bring KESTREL in without describing her
and she still sounds like herself; describe her and your description wins in
your pack only. A speaker nobody describes still works, in a neutral voice.
A pack that replaces a bundled one and has no `voices` keeps the bundled ones.
`SYSTEM` is the app's own voice; describing it changes only your pack's
SYSTEM lines, never the app's own readouts.

Import refuses a block it cannot use — a speaker that is not an object, a
word it does not know, a number out of range, an unknown field — and for a
bad field says which speaker, which field and what it takes. Names are never
translated, and neither is the block; `say` is in the pack's own `language`.
The shipped packs describe every character they use, and `campaign_test`
insists on it for them.

### Mission

```jsonc
{
  "id": "sp01",                       // unique across the pack
  "order": 1,                         // 1-based; drives the locked chain
  "codename": "DEAD DROP",            // short, shown large
  "title": "Dead Drop on Ninsei",
  "location": "Night Market / Ninsei Strip",
  "objective": "One line: what the runner is doing.",
  "brief": "Pre-run text. Newlines are fine.",
  "debrief": "Shown after a successful run.",
  "epilogue": "Optional. Shown after the last mission of a pack.",
  "opensOn": { "month": 12, "day": 25 }, // optional; seasonal packs only
  "suggestedGoal": { "type": "time", "value": 900 },
  "codex": [ /* CodexEntry */ ],
  "beats": [ /* StoryBeat */ ]
}
```

`suggestedGoal.type` is `time` (seconds) or `distance` (metres). It is only a
default — the runner picks their own target on the brief screen, and everything
below scales to whatever they choose.

Missions unlock strictly in `order` *within their pack*. Exactly one mission per
pack is playable at a time: the lowest-order one not yet completed. Packs are
independent — clearing one never gates another — and the runner chooses which
pack the ops screen shows from **All packs**. When the last mission of a pack is
cleared, the debrief offers the next pack in load order that still has missions
open.

`opensOn` holds a mission of a seasonal pack back until a day of its season:
RAUHNACHT's finale opens on 25 December. Once the mission before it is cleared it
shows as waiting, with its date, rather than locked, and its own signals wait with
it. From that day to the season's end it is open, and outside the season it never
waits, so a runner who comes back to the pack later is not held up by last
year's date. `campaign_test` checks that the day is in the pack's season and
that the first mission does not wait.

### StoryBeat

A beat is one interlude. It takes audio focus, speaks its lines in order, then
hands focus back.

```jsonc
{
  "id": "sp01_b4",                    // unique within the mission
  "headline": "TAIL DETECTED",        // optional HUD banner
  "at": { "fraction": 0.46 },         // when it fires — see below
  "unlocksCodex": "cdx_courier",      // optional
  "lines": [ /* StoryLine */ ],
  "chase": { /* Chase */ }            // optional
}
```

**Triggers.** `at` accepts any combination of:

| key | meaning |
|---|---|
| `fraction` | 0..1 of goal completion. Scales to the runner's chosen target. |
| `seconds` | absolute elapsed seconds |
| `meters` | absolute distance covered |

The beat fires as soon as *any* present threshold is crossed. `fraction` is the
right default: it makes a mission pace itself the same whether the runner picked
15 minutes or 10 kilometres.

Beats fire strictly in array order — a beat never overtakes an earlier one — and
at least 45 seconds apart, so two beats coming due together are spaced out rather
than stacked. Write them in ascending trigger order.

Convention used by the shipped campaign: a beat at `fraction: 0.0` to open, eight
or so in between, one at `fraction: 1.0` for the moment the target is met, and
one more at `fraction: 1.0` that lands about a minute later for runners who keep
going.

### StoryLine

```jsonc
{
  "speaker": "KESTREL",
  "text": "Channel's clean. Good, {callsign}.",   // {callsign}: see below
  "sfxBefore": "alert",               // optional, filename in assets/sfx/
  "sfxAfter": null,
  "pauseAfterMs": 260
}
```

`speaker` selects both the on-screen colour and the synthesised voice, as the
pack's [`voices`](#voices) describe them. Write it in capitals. A speaker no
pack describes still works — it just gets the neutral voice.

Keep lines short. They are spoken aloud to someone who is running, and the tests
enforce a 260-character ceiling.

**Naming the runner.** Write `{callsign}` in a line where the runner's
callsign goes. It is optional; a line without it plays as written. A runner
who keeps their callsign out of the story (**Settings → Identity**), or never
chose one, hears "runner" there instead, capitalised where it opens a
sentence, so write the line to work both ways: "Get home safe, {callsign}."
A runner can also tell the voices how to pronounce their callsign; the screen
still shows it as they typed it. Use it sparingly — a name lands harder in one
line of a mission than in every one. Signals never name the runner.

Available effects are whatever `tool/gen_sfx.dart` produces: `alert`,
`chase_start`, `chase_clear`, `chase_failed`, `glitch`, `objective`,
`goal_reached`, `heartbeat`, `unlock`, `comm_open`, `comm_close`,
`mission_success`, `mission_fail`, `ui_tap`, `ui_back`, `drone`.

`comm_open` and `comm_close` are played automatically around every beat — you do
not need to add them.

### Chase

Attaching a `chase` to a beat opens a timed pursuit as soon as the beat's lines
finish and the app has announced it.

```jsonc
{
  "seconds": 60,
  "paceFactor": 1.1,
  "pursuer": "MAINTENANCE DRONE",
  "escaped": [ /* StoryLine */ ],
  "caught":  [ /* StoryLine */ ]
}
```

The runner escapes if they cover `baseline × paceFactor × seconds` metres inside
the window, where `baseline` is *their own* speed over the preceding three
minutes. A chase is therefore equally hard for a 7:00/km jogger and a 4:00/km
racer, and impossible for neither. `paceFactor` between 1.1 and 1.25 is a real
effort without being a sprint.

The app announces every chase itself: the system voice says that it starts and how
long it lasts, the clock runs from there, and at the end it says whether the
runner got away before your `escaped` or `caught` lines play. Your lines need not
explain any of that, so let them react to it.

Chases can be turned off entirely in Settings; a mission with all its chases
disabled still plays every line.

### CodexEntry

```jsonc
{
  "id": "cdx_courier",
  "title": "Meat Courier",
  "category": "TRADE",                // free text; groups the codex screen
  "body": "A paragraph of world-building."
}
```

Entries appear in the Codex tab only after the beat whose `unlocksCodex` names
them has actually played. Define an entry in the same mission that unlocks it.

### Signals

Messages a handler sends **between** runs, delivered as notifications. Optional,
and they can sit on the pack, on a mission, or both.

```jsonc
"signals": {
  "reminder": [                       // nudges to go running
    { "from": "KESTREL", "text": "Courier job is still open. One package, one pickup, no questions." }
  ],
  "ambient": [                        // unprompted traffic; the city talking
    { "from": "PACHINKO", "text": "Someone is selling your gait signature in the night market. Badly." }
  ]
}
```

A pack pool is required — it is the fallback for a finished campaign. Mission
pools are optional in the format, but the shipped campaigns give every mission
two of each, and `campaign_test.dart` holds them to it.

On the **pack** they are generic: valid at any point, and the only thing left to
say once the campaign is finished. On a **mission** they belong to that mission
*while it is the one waiting to be run*, so a runner between operations hears
about the operation ahead of them. Both pools are drawn on together, which is
what stops a runner who goes out daily from seeing the same two lines all week.

Three rules, none of which the app can check for you:

- **No spoilers.** A mission's signals may only lean on what its `brief`
  already tells the runner, or on missions they have finished. They are read
  before the mission is played, not after.
- **Never a repeat of a beat.** These are newly written lines. Nobody wants to
  be told again what they already heard on a run.
- **Never spoken.** Signals are text in the notification shade and are never
  passed to the narrator, so they do not have to scan when read aloud.

`from` is a speaker, written as in a `StoryLine` — it sets the name on the
notification, and nothing else, since signals are never spoken. A shipped pack
has to describe it in `voices`. Keep the text under 180 characters; Android
truncates beyond roughly that, and `campaign_test.dart` enforces it.

### The weekly debrief

A third pool, pack-level only, because a debrief is about the runner's week
rather than whichever operation is waiting:

```jsonc
"signals": {
  "debrief": {
    "met":    [ { "from": "KESTREL", "text": "Week's closed and you are on the right side of it." } ],
    "missed": [ { "from": "SIX",     "text": "Short. There is still road left, and it is still Sunday." } ],
    "idle":   [ { "from": "KESTREL", "text": "Nothing on the board from you this week." } ]
  }
}
```

Only the **opening line** is yours. The app appends the figures — how far
against the target, how long the streak has stood — because those are different
every week and cannot be written in advance. So keep an opener under ninety
characters, say nothing specific about the numbers, and let it work for any
week that went that way. `campaign_test.dart` enforces the length and that all
three outcomes have copy: a runner who missed their target gets a message
exactly when silence would be least welcome.

**Treat a shipped line as fixed.** The app keeps every signal it has sent in
an archive the runner can scroll back through, and it stores a reference to
the line rather than a copy of it. Reword a line in a later version of your
pack and every past instance of it quietly drops out of that archive. Adding
new lines is always safe; changing old ones costs runners their history.

Write plenty of ambient lines. Nothing repeats until the pool is exhausted, so
the pool size is how long the noise stays fresh: a runner who asks for the
maximum fourteen a week works through twenty lines in ten days. The shipped packs
carry twenty generic ones each, and that is a floor rather than a target.

## Translating a pack

A pack can carry its own translations, so it stays one file you can share. Add
a `translations` block at the top level, with one entry per language: the
two-letter code, then each string by its key.

```jsonc
"translations": {
  "es": {
    "tagline": "Diez carreras por el corredor BAMA.",
    "sp01.title": "Entrega en Ninsei",
    "sp01.brief": "…",
    "sp01.sp01_b4.headline": "TE SIGUEN",
    "sp01.sp01_b4.0": "…"
  }
}
```

A pack can be translated from any `language` it is written in, and into
English too; a block in the pack's own language is refused. A pack written
in another language does not need an English translation: it plays as
written wherever there is no translation into the app's language. Adding an
`en` block lets runners who don't read the pack's language play it too. The
examples here assume an English pack.

The runner sees the translation when the app's language matches. Anything
not translated stays in the pack's language, with one exception: **a mission is
translated whole or not at all.** Until every string of a mission has its
translation, all of that mission plays in English, so a scene never switches
language partway through. The pack's own text — tagline, codex categories,
pack signals — is used string by string.

**Keys** are paths into the pack:

| key | the string |
|---|---|
| `tagline` | the pack's tagline |
| `signals.ambient.3` | the fourth pack-level ambient signal (also `reminder`, `debrief.met`, `debrief.missed`, `debrief.idle`) |
| `category.TRADE` | a codex category, once per pack however many entries use it |
| `sp01.title` | a mission's title (also `objective`, `brief`, `debrief`, `epilogue`) |
| `sp01.sp01_b4.headline` | a beat's headline |
| `sp01.sp01_b4.2` | the third line of that beat |
| `sp01.sp01_b4.escaped.0`, `sp01.sp01_b4.caught.0` | a chase's lines |
| `sp01.codex.cdx_courier.title` | a codex entry's title (also `body`) |
| `sp01.signals.reminder.1` | a mission's own signals |

Because keys are positions, a translation keeps working after you fix a typo
in the English. It goes wrong only if you insert or remove a line, which
shifts the numbers after it.

From a checkout of the repository, `flutter test
--dart-define=PACK=my_pack.json tool/write_pack_strings_test.dart` prints
every key of your pack with its English and a note on where it appears. That is the list to translate.

**Names are never translated**: the pack's `title`, a mission's `codename`
and `location`, speakers and pursuers. Runners talk to each other about these
places, so they keep one name in every language. Keys for them do not exist.

Import checks the block: a key the pack does not have is refused, with its
name, since a mistyped key would otherwise leave its mission in English
without saying why. Keep translations within the same length limits as the
English: lines 260 characters, signals 180, debrief openers 90.

**Voices.** A translated line is spoken by an offline voice of that language
when the phone has one installed, and each speaker keeps their pitch and
pace. If the phone has none, the line is spoken as the pack has it, in its
`language`, while the screen shows the translation, and the briefing tells the runner why.

The packs that ship with the app keep their translations in separate files,
`assets/missions/l10n/<pack>_<language>.arb`, which translators edit (see
[TRANSLATING.md](TRANSLATING.md)).

## Validating a pack

`test/campaign_test.dart` checks the shipped campaign for ordering, dangling
codex references, missing sound effects, over-long lines, malformed chases and
more. Point it at your own file to get the same checks.

## Sharing a pack

Export a pack from **RIG → Mission packs** with the share button beside it,
and anyone can import the file. To ship it with the app, for every runner,
send it in with [the form](https://github.com/jbinder/sprawlrun/issues/new?template=pack_submission.yml),
or open a pull request that adds the file to `assets/missions/`, lists it in
`MissionRepository.bundledPacks` and declares it in `pubspec.yaml`. Once it
ships, its text can be translated on Weblate like the other packs.
