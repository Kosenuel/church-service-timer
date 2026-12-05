# Screens panel: design note

What a stage screen shows used to be set in five places (the second
screen's settings, each paired stage screen's dialog, Web screens, Full
screen, the stage simulator) and the Slides page had its own **Send to**
boxes. The Screens panel replaces all of them with one idea: every screen
is in one named **group**, and each group shows one thing. A **scene**
sets every group at once, and a program segment can name a scene that is
applied when the segment starts. The approved mockup
(`screens-panel-mockup.html`) is the reference for layout, wording and
behaviour; the app's own theme and components replace its styling.

This note is the plan the feature is built to and is kept current.

## What a group can show (`lib/domain/screen_groups.dart`)

`screenShows`, one choice per group:

| Saved value | Words | What the group's screens draw |
|---|---|---|
| `timer` | Timer only | the countdown |
| `current` | Timer and segment name | the countdown with the segment band |
| `next` | Timer and up next | the countdown with the up next band |
| `only` | Up next only | the next item (end screen or clock when nothing is next) |
| `slides` | Slides | the slide on the screens; the countdown when none |
| `monitor` | Slides and timer | the confidence monitor; the countdown when no slide |

The first four are `stageLayouts`, unchanged. A group also keeps a
`fallback`: the last of those four it showed (default `timer`). While a
group shows Slides or Slides and timer and no slide is up (nothing sent,
after **Clear slide**, or Black for the confidence monitor), it shows the
countdown in its fallback layout, so it is never blank.

A group showing Slides (not Slides and timer) shows, after **Clear slide** or
Panic, the Standby screen chosen on the Slides page when that is not
Countdown; see `docs/LYRICS-DESIGN.md`, Standby screens.

## Data model

`AppState.screens` (`ScreenSetup`, saved key `screens`):

- `groups`: `[{id, name, show, fallback, cues, notices}]`, 1 to 12 groups, names 1 to
  40 characters, unique without regard to case. Ids are short random
  strings kept for life (`g` + 8 letters), except the groups the app
  starts with (`room` Church Auditorium, `stage` Stage Screens, `web`
  Web Screens) and the extra stage groups the migration may make
  (`stage-2`, ...). The three are the built-in groups: they are found by
  id, never by name, because the church may rename them.
- `defaultGroup`: the group a phone or tablet joins when it pairs for the
  first time, and where screens of a deleted group go.
- `scenes`: `[{id, name, shows: {groupId: show}}]`, at most 24, names
  unique. A scene only lists the groups that existed when it was saved
  (or updated); applying it leaves other groups alone, and ignores ids
  of groups deleted since.
- `members`: screen key to group id, **on this device only** (removed in
  `exportBackup`, kept on restore). Keys:
  - `this`: this device's own stage picture: the second screen window on
    a PC, host **Full screen**, and the **stage simulator**. They are one
    screen in the panel ("This computer" / "This phone"), because they
    show the same picture of the same device.
  - `pair:<saved device id>`: a paired phone or tablet (role stage or
    viewer), by its saved pairing identity.

  - `web`: the group of a browser that opens the plain address (no group
    link, nothing remembered): "New web screens" in the panel.

  A key with no entry, or naming a group that no longer exists, is in the
  default group. A screen is therefore always in exactly one group.

Web browsers are not stored on the host (they get a new token each time
they join). A browser remembers its group itself (`localStorage`) and
sends it when it joins; a per-group link (`http://host:8080/?group=<id>`)
does the same for a browser opened from it. A browser naming no group,
or one that no longer exists, joins the group for new web screens
(`members['web']`), else the default group. Moving a web
screen in the panel changes its group at once, and the page saves the
new one, so it stays there when it joins again.

A missing `screens` key (data from before this feature) is migrated once
at start (below), after the second screen's settings and the pairing
memory have been read, and saved. Until that save succeeds (a corrupt or
unwritable state) the same migration is used from memory.

The old per-screen settings (`SecondScreen.layout`, `fullScreenLayout`,
`simulatorLayout`, `webStage.stageLayout`, `SavedPairDevice.layout` and
the `LyricsLook` Send to booleans) are still read and written unchanged,
so an older version opened after this one still finds them, but nothing
in this version reads them after the migration.

## Migration (old settings to groups)

Inputs: this device's layout (the second screen's on a PC, Full screen's
on a phone or tablet) and Send to *Second screen*; the web screens'
layout and Send to *Web screens*; each saved paired screen's layout and
Send to *Stage screens*. A screen's choice is `slides` if its Send to box
was ticked, else its layout; the fallback is its layout either way.

| Old settings | Groups made |
|---|---|
| always | **Church Auditorium** {this}, **Stage Screens**, **Web Screens** {web}, in that order (default group: Stage Screens) |
| no paired screens | **Stage Screens** {} with the Stage screens choice |
| all paired screens the same | **Stage Screens** {all paired} |
| paired screens differ | **Stage Screens** {the most common choice; ties: the first saved}, then after Web Screens **Stage Screens 2**, **Stage Screens 3** ... for each other choice in the order first seen |

Web Screens shows what the web screens showed (the same as Church
Auditorium unless the two differed), with Shows cues off.

The default group is Stage Screens: a phone or tablet paired for the first
time is a speaker's screen, as it always was (Timer only, with cues).
Every browser joins as a new screen after the update, so the group for
new web screens is Web Screens. A new install runs the same migration with
the old defaults: Church Auditorium and Web Screens show Slides (Send to
Second and Web were on), Stage Screens shows Timer only (Send to Stage was
off).

### Groups saved before 0.41 (state version 19)

Before 0.41 the app started with two groups, Church Auditorium (this
computer's screens and the web screens) and Stage. State saved before
version 19, and a backup from before 0.41 when it is restored, goes through
`withStartingGroups` once. It is safe to run twice and finds the built-in
groups by id:

- a group with id `stage` still named exactly "Stage" is renamed Stage
  Screens (a name the church chose is kept, and so is "Stage" if another
  group already has the new name); `web` named exactly "Web screens" is
  renamed Web Screens;
- Web Screens (id `web`) is added when no group has that id and fewer than
  12 groups exist, showing what Church Auditorium shows (the timer when
  that was deleted) with Shows cues off; if its name is taken it is
  Web Screens 2, 3 ...;
- when New web screens points at Church Auditorium it now points at Web
  Screens; when the church chose another group it stays;
- the built-in groups come first (Church Auditorium, Stage Screens, Web
  Screens), then the church's own groups in their order. A deleted
  built-in group is not made again (Web Screens apart, which is new).

Scenes, members, the default group, quick message groups (a separate fixed
list) and segments' scenes refer to groups and scenes by id, so none of
them is touched. A scene saved before Web Screens existed has no entry for
it: applying it leaves Web Screens as it is, and it stays lit while the
groups it lists match. State version 19 (20 when the library holds the
newer lyrics shape, as 18 did) is refused by 0.40, which keeps the saved
state instead of saving it back. Backups keep their schema numbers because
their shape did not change: a backup that carries scenes is restored and
brought to the new shape, so restoring your own newer backup after deleting
Web Screens brings Web Screens back.

The web page forgets once, per browser, that it was in Church Auditorium
by default (`cst-group` equal to `room` is cleared the first time the new
page runs), so a browser joins Web Screens; any other remembered group, and
a group link, are kept. A browser tab opened before the update keeps
sending its old group until it is reloaded.

What is not carried over: the stage simulator's own layout. The
simulator now shows This computer's group (it was a preview of a stage
screen, not a screen people watch). On a PC, Full screen already
followed the second screen, so nothing changes there.

## Snapshots (what each screen receives)

The host decides per screen. `ScreensController.decorate(data, key,
kind)` adds to the snapshot a screen would get anyway:

- `stageLayout`: always one of the four countdown layouts: the group's
  choice, or its fallback for Slides and Slides and timer. Every older
  screen understands it.
- `stageShow`: the group's choice (new; older screens ignore it).
- `lyrics`: the slide, only for a group showing `slides` (as Send to did).
  With nothing put up before the service, it is the pre-service loop's
  step (a slide of an item, or its countdown slide) for every group showing
  `slides` that the loop's **Shows on** does not leave out
  (`PreServiceLoopController.fieldFor`); a group showing `monitor` keeps
  its countdown. See docs/LYRICS-DESIGN.md, "The pre-service loop".
- `confidence`: only for a group showing `monitor` while a slide (not
  Black) is up: `{v, key, kind, label, text, title, detail, reference,
  next: {label, line}}`. Older screens ignore it and show the countdown in
  the fallback layout, which is the safe fallback for a screen that does
  not know the confidence monitor. No version check is needed for this;
  the pairing hello now also carries the app version and a `features`
  list (`confidence`), so the panel can say "Older app: shows the
  countdown" beside such a screen.

The web page gets the same three things through `/api/state` (`layout`,
`show`, `lyrics`, `confidence`) and its `group` (`{id, name}`).

Overrides keep today's order on every screen (`StageSurface`): sharing
stopped, then a quick message to that screen, then a slide (Slides) or
the confidence monitor (Slides and timer), then Blank, cues, Show clock
and the countdown. So, as before, a slide stays up over Blank and cues on
the screens showing slides, and Black (from the Slides page) blacks
those. The confidence monitor shows the countdown time on its right
whatever Blank or a cue does, because it is for the person on stage; a
quick message still covers it. The LED sign is not touched.

## The confidence monitor (`lib/pairing/confidence_monitor.dart`)

For a worship leader or speaker facing the room. On the stage theme's
background, never a picture:

- Left, about 62% of the width: the slide's words, as large as fits,
  in the theme's text colour (a label line above in the accent).
- Right: the countdown in fixed-width digits; amber in the warning
  period; in overtime red with `+mm:ss`. Gentle: red digits and a red
  frame round the time panel. Strong: the time panel turns red with dark
  digits. Strongest: as Strong, pulsing. Only the panel changes, so the
  words stay readable. Under it, NEXT and the next slide's label and
  first line ("Chorus · It is well with my soul"), or "Last slide".
- Upright (a phone on a stand): the words on top, the time and next
  below.
- With no slide showing: the countdown, full size, in the fallback layout.

## Scenes and segments

- **Save as scene** stores what every group shows now (not Shows cues). Scenes can be
  renamed, updated (to what the groups show now) and deleted. A scene is
  lit in the panel while every group it lists shows what it says.
- A program segment may name a scene: `Segment.sceneId` and
  `Segment.sceneName`, saved as `"scene": {"id": ..., "name": ...}` in
  programs, program files and backups (only when set, so plain programs
  stay readable by earlier versions; a program with a scene is not).
- When a segment **starts** (Start, Next, a jump, Undo back into it, a
  paired operator doing any of these), its scene is applied in the same
  save as the move. The operator can change any group afterwards; the
  next segment with a scene takes over when it starts. A segment with no
  scene changes nothing.
- A scene is found by id, then by name (ignoring case), so a program
  from another device uses a scene of the same name here. Neither found:
  the segment changes nothing, and the program editor says quietly
  "Scene “Worship” is not on this device. This segment changes nothing."

## Shows cues (per group)

`ScreenGroup.cues`. What counts as a cue: whatever puts something other
than the countdown, clock or end screen on stage screens from Live: a
stage cue (`cue` action), a warning cue (`automaticCue`, stage
warnings) and a message from Live's composer (`message` action), all of
which `Session.hasManualCue` / `hasAutomaticCue` cover, plus quick
messages to stage screens (`quickMessage`). Blank, Black and Show clock
are not cues and apply as before.

- The host marks a snapshot with a cue showing (`cue: true`) and adds
  `plain`, the display fields of the same snapshot without the cue
  (`stageCueKeys`). `decorate` always takes `plain` off; for a group with
  cues off it puts the `plain` fields in place of the cue's, drops `cue`,
  and drops `quickMessage`, `messageId` and `messageSeen` (restoring
  `blank`). An older paired or web screen draws what it is sent, so it
  never sees a cue either.
- Cues on, countdown layouts: as before.
- Cues on, Slides: a full-screen cue would hide the words the person is
  singing from, so it is drawn as a band across the bottom (a top banner
  cue across the top), with the existing banner colours and flash, still
  and wrapped (`stageSlideCueText`); the slide's words re-fit above the
  band. Decision: a full-screen cue never covers the whole slide. A
  quick message still covers the slide, as before (it is meant to stop
  the speaker).
- Cues on, Slides and timer: the cue takes the time's place in the right
  panel, the time stays in the panel's heading, the words stay.
- Defaults: the migration sets Stage Screens (and Stage Screens 2...) on, Church
  Auditorium and Web Screens off. New groups start off, with the switch on the card. This
  changes what the second screen and web screens did (they showed every
  cue); the CHANGELOG says so.
- The stage simulator on Live always shows cues (`decorate(cues: true)`):
  it is the operator's own preview of a stage screen, and a cue sent must
  be seen there. Full screen and the second screen follow the group.
- Scenes save and restore what a group shows, not Shows cues: it says
  who looks at the screens, not what the moment needs.
- The LED sign is unchanged.

## Notices (the scrolling notice)

A short line, typed by the operator, that scrolls along the bottom of the
screens over whatever they show (a slide, Standby, a picture, the timer)
without replacing it: "the owner of the car with plate UBA 123X, please come
to the welcome desk". It is not a slide and not a page of its own. The
files: `lib/domain/notice.dart` (data, the geometry and the speeds),
`lib/app/notice_controller.dart` (the host), `lib/pairing/notice_band.dart`
(the band on a screen), `lib/screens/notice_bar.dart` (the operator's bar).

- **Shows notices (per group).** `ScreenGroup.notices`, a switch under
  Shows cues on each group's card, **on for every group** (new installs,
  installed apps, groups made later). It is separate from Shows cues: a
  notice is for everyone in the building, a cue is for the person
  speaking. Scenes leave it alone, as they do Shows cues. Saved with the
  group (`notices`; a group saved before it reads as on) and carried by
  backups: a backup carries the groups (schema 13) when there are scenes
  **or** a group has the switch off, so a restore does not turn it back on.
- **The bar.** In the "On the screens now" pane on Slides (under the live
  note's box, above the strip of settings) and under the stage picture on
  Live. One row until opened ("Notice", its state, a Show or Stop button).
  Opened: the text box (120 characters, with a count), **saved notices**
  as chips (a tap fills the box; a notice with `___` has the blank
  selected, so the operator types straight into it; × removes one, with
  Undo; **+ Save this notice**), **How many times** (Once, 3 times, Until
  I stop), **Speed** (Slow, Normal, Fast), **Show on** (a chip for each
  group), **Show** (**Show again** while running) and **Stop now**. The
  status line says "Not showing", "Showing on 3 groups · 2 of 3" or
  "… · until you stop it". **Show a notice** in Commands opens the bar and
  puts the keyboard in the box, going to Slides first from any other page.
- **Which groups.** The chips start as each group's Shows notices switch.
  Ticking or unticking a group is for this notice only (the switch is not
  changed); **Follow the Screens page** puts the ticks back. The groups are
  fixed when Show is pressed. The LED sign never shows a notice (it is not
  in a group and is not fed by a snapshot).
- **What is kept.** The saved notices, and the last How many times and
  Speed, are in the app's state (`AppState.notices`, written only when
  they differ from the starting ones) and in backups (key `notices`, only
  when they differ from the starting ones). The starting notices are the
  three examples (lost child, car blocking the gate with a blank for the
  plate, second service); data without the key reads as them.
  **Versions** (`AppState.usesNotices`): while the saved notices or choices
  differ from the starting ones, or a group has Shows notices off, the
  saved state is **version 24** and a backup **schema 19**, the next steps
  after the pictures' 23 and 18, so a version from before notices refuses
  them rather than saving them back without the notices or with every
  switch on again. Otherwise nothing is marked and everything stays at the
  version it was. Library files carry no notices and are unchanged.
- **On the screens.** A band a tenth of the screen's shorter side tall
  across the bottom (a gold line along its top, a small NOTICE tab at its
  left, the text in white, 5% of the shorter side), laid out as the mockup.
  The text moves right to left at a speed that is the same share of the
  screen's width a second on every screen (Slow .11, Normal .16, Fast .23
  screens a second), so a phone and a projector look alike. Whatever is
  showing makes room: the words of a slide, a Bible slide's footer, a
  Standby screen's words, the countdown. **With a cue band** the cue keeps
  the bottom edge, the notice runs just above it and the words make room for
  both; when the cue goes the notice drops back to the bottom (a cue along
  the top leaves the bottom to the notice). **On a screen where a cue fills
  the whole screen** (timer-only groups) the cue is drawn above the notice,
  which runs along the bottom under it; they never overlap. **With the live
  note** (screens facing the stage) the live note's gold band keeps the top
  and the notice the bottom, and the picture takes the height between them;
  the notice is sized by the whole screen, so it keeps its size when a live
  note comes or goes. The web page does the same (`--ln` at the top, `--nb`
  at the bottom).
- **With the verse band (0.41).** A slide whose words are in the bottom
  band (see LYRICS-DESIGN.md, "The bottom band") is never covered: from the
  bottom edge up the order is the cue band, the notice, then the band, which
  is lifted by their height and keeps its own. `StageBannerFrame`'s builder
  already says how much room the cue and the notice take; the band slide
  uses it as `LyricStage.bandLift` instead of padding, so the background
  still fills the screen. With plain green (for a video mixer) the notice
  and the cue are still drawn over the green, so turn off Shows cues and
  Shows notices for the group on that screen.
- **Black.** The screens are black on purpose, but a notice is for
  something that cannot wait (a lost child), so **a notice still shows over
  Black** (`noticeShowsOnBlack`, one constant). Stop now and Panic take it
  off.
- **Counting and stopping.** The host counts the passes by time (Once, 3
  times, until stopped) from the text's measured width on a reference 16:9
  screen of 1920 x 1080, and tells every screen to start and stop, so all
  screens stop together (a screen of another shape takes a different time
  for a pass, because the text is a different share of its width, and is
  stopped by the host mid-pass if need be). **Stop now, Panic and the end of
  the service stop it. Clear, Black, Next, another slide and Esc do not.**
  Editing the text while one runs changes nothing; Show again restarts with
  the new text.
- **Reduced motion.** With the screen's reduced-motion setting it does not
  move: it shows a few whole words at a time (up to 34 characters), still,
  each for 3.4, 2.5 or 1.8 seconds by speed, then the next few, round again.
  The web page does the same with `prefers-reduced-motion`.
- **Cheap to draw.** The text is laid out once and only moved (a
  `CustomPainter` repainting from the animation), inside its own
  `RepaintBoundary` inside the band's, so a frame of the scroll records one
  picture and nothing under the band is drawn again (`test/notice/
  notice_stage_test.dart` holds it with the frame meter). There is one
  animation, and none while it is not running.
- **What each screen is sent.** `ScreensController.decorate` adds
  `notice: {id, text, speed}` to the snapshot of a screen in a group the
  notice went to (not to a phone that follows the rundown rather than the
  stage). It is the same for this computer's second screen and full screen,
  the stage simulator, paired phones and tablets and web screens (the page
  gets it in `/api/state`, `notice`, with only known values). The field is
  optional: an older screen ignores it and is sent exactly what it was
  before (a test takes the field off and compares); a host from before sends
  none and the screens show what they always did. `id` changes with every
  Show, so a screen restarts the animation for Show again. A screen that is
  not being kept up to date (stale) hides it.

## The LED sign's preview

- The display in use is one of the LED sign, stage screens or the
  simulator (`AppController.destination`), and the sign is only sent
  output while it is the display. So the sign gets its own preview on
  Live when a real sign is the display: a small strip (its 32 × 16 dots,
  its name, its state) above the stage picture, which is what this
  device's own screen shows (its group). With the LED simulator as the
  display the big preview is the simulated sign, as before, and the
  Simulate chooser (LED sign or Stage screen) stays: it decides what the
  Simulator stands in for, not only what the preview shows. Without a
  sign nothing changes, so churches without one lose no space.
- The Screens panel has an LED sign card beside the groups, shown when a
  sign is set up or the LED simulator is in use: the dots, its state
  (Connected, Connected · output held, Reconnecting…, Not found) and
  "Shows the countdown and cues. Never slides." It has no tiles and no
  group.
- The dots are `HardwareDisplay.preview`: the app's copy of what it last
  sent and the sign accepted, never a read-back, and the wording says
  "what was sent to it". Not connected, the picture is dimmed and the
  state is in the warning colour.

## Backups

- Backups carry `screens` (groups, default and scenes; never `members`)
  when there is at least one scene, as schema version 13; plain backups
  stay at the version they were. Restoring one replaces groups and
  scenes; this device's members stay, and a screen whose group is gone
  is in the default group.
- Programs carry scene id and name only (above).

## What replaces what

| Before | Now |
|---|---|
| Settings › Screens & devices › Second screen: layout tiles | "Shows: Church Auditorium · Slides" and **Screens** |
| Paired device › Screen options: layout tiles | the group chooser, what that group shows, and **Screens**; the old "Screen group" (who gets quick messages) is now called **Message group** |
| Web screens: "Stage displays show" tiles | "Web screens join Web Screens ..." and **Screens**, with per-group links |
| Full screen's layout tiles (phone) | the group line and **Screens** |
| Simulator's layout tiles in Choose display | the group line and **Screens** |
| Slides page Send to (the Screens row's chips behind Change) | the Screens row shows the groups showing slides ("Church Auditorium · Web Screens"; "2 groups" in the header button); opened, what that means for cues and an **Open Screens** button. With none: "No screens are showing slides" in the row, and **Show slides in Church Auditorium** under the row and under the status line. Passages sent from Ready follow the groups exactly as Library slides do |

## Screen awake

`wantsScreenAwake` keeps the lyrics rule with the new meaning of "a slide
is on a screen": a slide or Black is up and at least one group with a
screen in it shows Slides or Slides and timer.

## Decisions the owner may overrule

- The default group (new paired phones) is Stage Screens; browsers that
  open the plain address have their own setting, New web screens (Web
  Screens at first).
- The stage simulator's own old layout is not migrated; it follows This
  computer's group (and always shows cues).
- The old quick-message audience groups (General, Preacher, Choir, Media
  desk) stay, renamed **Message group**, instead of becoming screen
  groups.
- Black from the Slides page puts Slides groups to black and turns the
  confidence monitor back to the countdown.
- Programs carry a scene's id and name only, not its definition; backups
  carry the definitions.
- A program with a scene on a segment cannot be opened by an earlier
  version (its segment has a new field).
- A notice shows over Black (a lost child matters more than a black
  screen), and each group has its own Shows notices switch, on to begin
  with, instead of following Shows cues.
- Saved notices or choices that are not the starting ones, or a group with
  Shows notices off, mark the saved state (24) and backups (19) as newer,
  which an earlier version refuses.
- In the pane on Slides the Notice bar sits under the live note's box (the
  live note is for the stage only, the notice for everyone), and the
  preview there is 256 wide at 1366 x 768 (it was 312) so the pane still
  fits without scrolling.
- The verse band is the top of the stack: cue at the bottom edge, notice
  above it, the band above both (it moves up, and keeps its height).
- The band is cut for every screen, so Full screen slides and band slides
  differ in number; the band is app-wide (one Look), not per group.
- Plain green goes to this computer's second screen only, not to web
  screens (a browser source in OBS would show the background there).
- The Library's short label for + Announcement is **+ Announce** (it was
  + Notice), so "Notice" means only the scrolling notice.

## Phases

1. Domain model, migration, `ScreensController`, unit tests.
2. Per-group snapshots on every screen type, the confidence monitor in
   the app and on the web page.
3. The panel, the Live button and header icon, Commands.
4. Old choosers and Send to replaced.
5. Scenes on segments, the program editor, import and export.
6. Goldens, this note, CHANGELOG.
