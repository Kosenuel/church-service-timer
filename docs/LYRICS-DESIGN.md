# Lyrics: design note

The feature's user-facing name is **Slides** (the page, the Live button, Commands, **Clear slide**, and the library column, **Library**). Code, files, saved keys and this note keep the working name Lyrics.

Song words, Bible verses and announcements on the second screen, web
screens and stage screens. This note is the plan the feature is built
to, and is kept up to date as it changes. The approved mockup is the
reference for layout, wording and behaviour; the app's theme and
components replace the mockup's own styling.

## Where it lives

- A **Lyrics** page in the navigation, directly after Programs (bottom
  bar, side rail, the desktop tabs in the header, Go to in Commands).
  The page keeps its own number (`lyricsPage = 4`) and is placed third by
  `homePageOrder`, so Live, Programs, Reports and Settings keep 0 to 3 and
  every existing test, key and setting that names them is unchanged.
  Swiping between tabs follows the order on screen.
- A **Lyrics** button on Live opens the same page. In Classic and on a
  phone or tablet it sits beside **Change display** under the display
  preview (stage screens: under the stage preview), and while lyrics are
  on the screens a line says what is showing, with **Clear lyrics**. A
  desktop layout (Three panes, The dial, Mission control, Keys) keeps its
  panes to the window, so the button is an icon in the header there, lit
  while lyrics show, with what is showing in its tooltip; **Clear lyrics**
  is also in Commands (Ctrl+K) whenever lyrics show.
- The page fills the window. At 1100 wide and more it has the mockup's
  three columns (Stored songs, the slides, On the screens now), each
  scrolling on its own. Narrower (phones, tablets upright, small windows)
  it is one column with a bar along the bottom: Previous, Next, Clear
  lyrics and Black stay under the thumb.

## Data model (`lib/domain/lyrics.dart`)

`LyricItem` is one thing in the library:

| Field | Song | Bible verses | Announcement |
|---|---|---|---|
| `id` | random, kept for life | | |
| `kind` | `song` | `scripture` | `announcement` (and `sermon` and `picture`, below) |
| `title` | the song title | the reference, e.g. `John 3:16-18` | the title |
| `words` | the words as typed or pasted | pasted text (custom set) | the body |
| `linesPerSlide` | 0 (as typed), 2 or 4 | | |
| `by` | optional credit line, list only | | |
| `version` | | `KJV`, or what the operator typed (e.g. `NLT`) for pasted text | |
| `verses` | | the looked-up verses `{c, v, t}` | |
| `detail` | | | optional date, time or place line |
| `updated` | wall time of the last save | | |
| `tags` | free words, each once (any kind) | | |
| `archived` | out of the list until shown (any kind) | | |
| `sections`, `order` | named sections and the order of play (since 0.40) | | |
| `from`, `until` | | | optional first and last day, `2026-11-30` |

A `sermon` (0.41) is slides made in the slide editor, and so is an
announcement of several slides (`deck`, see Sermons and the slide editor).
A `set` (0.40) was a named list of Bible passages kept together; one is
read as a sermon of Bible passage slides, and saved as a set again while
it uses nothing else (see Sets become sermons). Every new field is left out
of the saved item at its default, so an item that uses none of them is
saved exactly as before.

Looked-up verses are copied into the item, so a saved reading never
depends on a Bible file being present later (and a backup carries it).

`LyricSlide` is what one slide shows: `label` (Verse 1, Chorus, Slide 3,
John 3:16-17), `text`, and for verses a `reference` line ("John 3:16 ·
KJV"), for announcements `title` and `detail`. A slide of a looked-up
Bible passage also has `passage` ("Zechariah 1:9-10 · KJV", what was
asked for), `shown` ("verses 9-10") and `beyond` (a verse past the
passage); see Bible passages on the screens. Slides are worked out from
the item every time (`LyricItem.slidesFor(mode)`, with `slides` the
default cut), never saved.

### Song words to slides (`parseSongSlides`)

- Windows (`\r\n`) and old Mac (`\r`) line endings, tabs, non-breaking
  and zero-width spaces are normalised; each line is trimmed; a line of
  spaces is blank.
- A blank line starts a new slide.
- A heading line (Verse, Verse 1, Chorus, Refrain, Bridge, Pre-chorus,
  Intro, Outro, Tag, Ending, optionally numbered, in brackets or followed
  by a colon or full stop) names the slide and is not shown. A heading in
  the middle of a block starts a new slide too, and a heading on its own
  names the slide after it.
- **Lines on a slide**: As typed keeps each block whole; 2 or 4 splits a
  block into slides of that many lines, each keeping the block's name.
- A slide with no heading is "Slide N".
- Since 0.40 the words are read as blocks first (`songBlocks`: the lines
  of each block and the heading that named it; a heading with nothing
  before the next heading or the end is a block with no lines, a part to
  play again). `parseSongSlides` cuts those blocks into slides exactly as
  before, and `splitSongSections` turns them into sections (see Managing
  the Library), so there is one reader of song words.

### Bible verses (`lib/domain/bible.dart`)

- The King James Version (1769 text, public domain) is bundled as
  `assets/bible/kjv.txt.gz` (about 1.4 MB). Format, one UTF-8 line each:
  a header `CSTBIBLE 1|KJV|King James Version (1769)|Public domain`, then
  `#Book name` before each book, `@` before each chapter and one verse
  per line. Other translations can be added in phase 2 as downloaded
  files in the same format in the app's data folder; `BibleLibrary`
  already lists translations by code, and the lookup takes the code.
- Source: `aruljohn/Bible-kjv` (MIT for the files; the text is the
  public-domain KJV), fetched from
  `https://raw.githubusercontent.com/aruljohn/Bible-kjv/master/<Book>.json`
  on 23 November 2026. Checked: 66 books, 31,102 verses; compared with two
  other public KJV files (`thiagobodruk/bible` `en_kjv.json` and
  `scrollmapper/bible_databases` `KJV.json`): this one keeps "LORD" in
  small capitals as LORD, the 1769 punctuation ("without form, and
  void") and spellings ("instructer"), and has no stray spaces before
  punctuation, which the others had. Trailing spaces were trimmed.
- References: `John 3:16`, `John 3:16-18`, `John 3:16–4:2`, `Psalm 23`,
  `Ps 23:1-3`, `1 Cor 13:4-7`, `1Co 13`, `First Corinthians 13`, `Song of
  Songs 2`, `Jn 3 16`. Book names and common abbreviations are matched
  without case or full stops. Bad input gets a message that says what to
  fix ("There is no chapter 40 in John: it has 21.", "Try a book and
  chapter, such as John 3 or Psalm 23.").
- Slides: see Bible passages on the screens below. The old fit by about
  280 characters (`scriptureSlides`) is kept only for pasted text and for
  verses of a translation that does not come with the app.
- No copyrighted translation is bundled (the NLT belongs to Tyndale).
  **Paste from another translation** (the Bible verses tab; it opens the
  Add Bible verses editor on its paste box, with no KJV lookup, since
  search does that) takes any text with its own reference line, split
  into slides at blank lines and by length. Saved Bible verses items,
  and their Edit with **Find in the KJV** / **Another translation**, work
  as before.

### Announcements

A title, a body and an optional detail line (date, time, place), as one
designed slide: the title large in the accent colour, the body under it,
the detail line smaller, left or centre aligned as the screen look says,
on the same backgrounds. Saved in the library like songs.

## The Slides page (layout)

The page was tidied so the output pane stays calm and the four buttons
never scroll out of reach (`lib/lyrics/slides_parts.dart` holds the
pieces laid out on their own).

- **Library** (left, 328 wide; see Managing the Library for its tools): the search box, then four tabs by their
  full names, **Songs**, **Bible verses**, **Announcements** and **All**
  (`AppState.slidesTab`, default All so nothing in an existing library
  is hidden). The tabs share the leftover width round their names; when
  the names do not fit (a phone, large text) the row scrolls sideways
  instead of squeezing or cutting a name. While searching, the tabs go
  and the search covers every kind. Each tab has its own empty line. The
  two Add buttons are one quiet row pinned to the bottom of the card
  (**+ Song**, **+ Announcement**); only when the full words do not fit
  on one row do they become + Song and + Announce, and only if those do not
  fit either do they wrap. Their tooltips and screen-reader names always
  say the whole thing. King James passages are found and saved from the
  search box (Save to Library in Today's plan), so there is no button for them;
  the **Bible verses** tab has **Paste from another translation** at the
  top of its list instead.
- **Slides** (middle): Today's plan, the item's title with its list
  line under it and Edit, the slide grid, and the keys as one quiet line
  under it (on a touch screen, "Tap a slide to show it").
- **On the screens now** (right; on a phone one card with the pane's parts
  and the bar along the bottom). Top to bottom
  (`lib/lyrics/screens_now_parts.dart`, put together in `lyrics_page.dart`):
  - **Header**: the label, one **state pill** and a compact button naming
    the screens that show slides ("Church Auditorium", "2 groups", "No
    screens"), which opens the Screens section below. The pill says
    **LIVE** (a slide is up), **STANDBY** (cleared, a Panic screen, or
    nothing put up yet) or **BLACK** (Black on, including Panic set to
    Black), in the theme's error, warning and muted colours with the word
    in the pill, so colour is never the only sign. LIVE also puts a round
    outline of the same colour on the preview (the room for it is always
    kept, so the picture never moves). In a narrow card the pill and the
    screens button go on a second line under the label.
  - The **preview** as before.
  - **Slide marks** under it (`SlideMarks`): one mark for each slide of
    the item on the screens, or of the one chosen in the Library with
    nothing up. The showing one is lit (and taller), earlier ones are
    dimmer, and a click or tap goes to that slide. Each has a tooltip and
    a screen reader name ("Go to Chorus", "Go to verse 16"). Past the end
    of a Bible passage no mark is lit and all are dimmed. **More than 24
    slides are grouped**: the bar never has more than 24 marks, each then
    standing for a run of slides (tooltip "Slides 31 to 33") and going to
    the first of them, so a mark stays wide enough to hit.
  - **One status line** (`maxLines: 1`, never wrapped): title and part at
    the left ("Amazing Grace · Verse 2", "Psalm 23:1-3 · verses 1-3",
    "Black on the screens", "Standby · Welcome", "Panic · Logo", with
    "· on no screen" when no screen is chosen), "2 of 4" at the right.
    Past a passage a small gold **Beyond the passage** tag is on the same
    line (it replaced the two-line gold note; the full sentence is the
    tag's tooltip).
  - The **Next box** keeps its small picture: the thumbnail, a small NEXT
    label, the slide's name and under it the song or passage (or "Starts
    with Verse 1", "After the passage you asked for"); with nothing up it
    says what Next starts, and "Nothing comes after this".
  - **Next** (the big filled button) with **Previous** beside it, about
    1 : 2.2, each with its key hint; then **one strip of four equal, quiet
    buttons**: **Clear** (Esc), **Black** (B), **Panic** (P, in the
    warning colour) and **Go back** (Backspace). The one in force (cleared,
    black or panic) stays lit, with a fill and bolder words as well as
    colour, and says "on" to a screen reader; Go back is off with nothing
    to go back to. On a phone these six are in the bar along the bottom,
    as before (Panic lit there too).
  - **Panic can be held** (see Panic below).
  - **The Notice bar** (`lib/screens/notice_bar.dart`), one row under the
    live note's box, above the strip of settings: a megaphone, NOTICE, its
    state ("Not showing", "Showing on 3 groups · 2 of 3") and a Show or Stop
    button; the row opens in place to the text box, saved notices, How many
    times, Speed, Show on, Show / Stop now. It scrolls a notice along the
    bottom of the screens over the slide; see docs/SCREENS-PANEL-DESIGN.md,
    Notices. Closed it is one line, so the pane still fits 1366 x 768 with
    nothing to scroll (the same test holds it); the strip of settings
    stays the last thing in the pane, so a section opened below it
    scrolls as it did. Esc does not stop a notice. The pane's picture does
    not draw the notice.
  - **A strip of four settings**: **Screens**, **Background**, **Look**
    and **Standby**, each cell with its name and what is chosen now (cut
    with an ellipsis). A tap opens that section in place below the strip,
    one at a time; the same cell again, or **Esc**, closes it (Esc closes a
    section before it clears anything: `LyricsController.paneSection`).
    A section that has just opened is scrolled into view in the pane's own
    scroll. On a narrow card (a phone, large text) the strip is two rows
    of two. What each section holds is what the rows held:
    - **Screens**: the chosen targets, the existing Send to chips and
      note. "No screens are showing slides" and "The second screen is not
      showing" stay visible with the strip closed.
    - **Background**: the picker with a chip for each group (Designs,
      Nature, People, Your picture; the current background's group first),
      the tiles, the note and Photo credits.
    - **Look**: a summary built from the look ("Dim 70% · Medium · Centre
      · Gentle · Countdown", "Not dimmed" on Linen, "Two verses" and so on)
      in the cell; opens to Dim, Text size, **Verses per slide**, Align,
      Motion and Countdown in the corner.
    - **Standby**: the choice's name ("Welcome", or "Welcome · no logo
      yet"); opens to the five choices as chips, the note where to add a
      logo, the sermon title box, **Panic (P) shows** and **Show it on the
      screens now**.
  - **Fit**: at 1366 x 768 with a service running and every section closed
    the whole pane is in view with nothing to scroll (a test holds it);
    with a section open the pane scrolls inside itself.
- Which section is open is not remembered (it is closed on a fresh
  start); the Library's tab is kept on this device only, like
  `dismissedHints`. `AppState.slidesOpen`, which kept the open rows
  before the strip, is still read and written but no longer used.
- Keys: each cell of the strip is one focusable button (Tab reaches it)
  that a screen reader hears as expanded or collapsed. Enter opens and
  closes it; Space does too while it has the keyboard
- **On the screens now** (right; on a phone the preview card, the rows
  card and the bar along the bottom): the preview; a one-line status
  (`maxLines: 1`, never wrapped: "Amazing Grace · Verse 2 · 2 of 4",
  "Psalm 23:1-3", "Black on the screens", with "· on no screen" when
  no screen is chosen); one row of **Previous**, **Next** (widest,
  filled), **Clear** and **Black** (black while on). The four never
  wrap: the keys under the words are dropped first, then the four words
  shrink together (to at most 60%, then a FittedBox). Above them a small
  **Next box** shows the slide Next will put up (or says there is none),
  and under them a second, shorter row holds **Go back** (Backspace) and
  **Panic** (P). Then four rows with hairlines between:
  - **Screens**: the chosen targets as text and **Change**, which opens
    the existing Send to chips and note in place (not remembered). The
    send-to state and logic are unchanged. "The second screen is not
    showing" stays visible with the row closed.
  - **Background**: a swatch, the background's name and a chevron; opens
    to the picker with a chip for each group (Designs, Nature, People,
    Your picture; the current background's group first), the tiles, the
    note and Photo credits.
  - **Look**: a summary built from the look ("Dim 70% · Medium · Centre
    · Gentle · Countdown", "Not dimmed" on Linen, and "Two verses" and so
    on when Verses per slide is not Fill the screen); opens to Dim, Text
    size, **Verses per slide**, Align, Motion, **Drop shadow** and Countdown
    in the corner (the last two are switches).
  - **Standby**: the choice's name ("Welcome", or "Welcome · no logo yet");
    opens to the five choices as chips, the note where to add a logo, the
    sermon title box, what Panic shows and **Show it on the screens now**.
  In a narrow card the value goes under the row's name.
- Background, Look and Standby start closed; which are open is
  `AppState.slidesOpen` (`background`, `look`, `standby`). Both it and the tab are
  kept on this device only, like `dismissedHints`: removed in
  `exportBackup`, untouched by a restore, and a missing or unknown value
  reads as the default. The panel keeps its own copy, so a tap shows at
  once even while a save is under way, and saves after it.
- Keys: each row's header is one focusable button (Tab reaches it) that
  a screen reader hears as expanded or collapsed. Enter opens and
  closes it; Space does too while the header has the keyboard
  (`slidesFoldHasFocus`), and moves to the next slide everywhere else.
  The arrows, Esc, B, / and Ctrl+F work as before.

### Emphasis marks in pasted words

Words pasted from lyrics sites, chat apps and notes apps carry Markdown
or WhatsApp emphasis: `_(x2)_` (italic), `**Chorus**` (bold). The app
has no emphasis syntax of its own, so the marks were printed on the
cards, the preview and every screen. `lyricShownLine` takes a pair of
`_`, `__`, `*` or `**` off round words when the slides are made (song
lines before the heading check, so `_Chorus_` names a slide; an
announcement's title and words; pasted Bible text). A lone mark, one
inside a word (`snake_case`) or a sum (`2*3*4`) stays. The saved words
keep exactly what was typed. Since screens get the slide's text from the
host, the second screen, paired screens, web screens, full screen and
the simulator all show it the same way, whatever version they run.

## Where state is saved

`AppState.lyrics` (`LyricsLibrary`, saved key `lyrics`):

- `lastUsed`: item id to the wall time it was last put on the screens;
  ordering state, kept apart from the item records.
- `items`: the library (at most 2,000 items since 0.40, 300 before), shown in the left column as
  **Stored songs**: every stored song, Bible passage set and announcement,
  searchable by title and words, most recently used first (then most
  recently saved).
- `look`: the screen look (since 0.41 a look for each kind: see A look
  for songs and another for Bible passages; what follows is the one look,
  and the Songs look with the switch on): `background` (default `mountain_dusk`),
  `dim` (0 to 90, default 70), `size` (`s`, `m`, `l`), `align`
  (`center`, `left`), `chip` (countdown in the corner, default on),
  `motion` (`gentle` or `still`), `versesPerSlide` (`fill`, `1`, `2` or
  `3`; left out of the saved look while it is `fill`, and a missing or
  odd value reads as `fill`), and Send to: `second` (on), `web` (on),
  `stage` (**off**), `shadow` (the Drop shadow, default on; left out of the
  saved look while on, and a missing or odd value reads as on, so saved state
  and backups from before it have the shadow, and neither version number
  changes), and `standby` (what the screens showing Slides show
  after Clear; left out while `countdown`, and a missing or odd value reads
  as `countdown`).

A missing `lyrics` key reads as an empty library with the default look,
so saved data from before this feature loads unchanged; the saved-state
version stays 16, so earlier versions ignore the key. (Since 0.40 the
saved state is version 18 while the library uses tags, archived items,
sections, dates or sets: see Managing the Library.)

Backups (`exportBackup`) carry `lyrics` (items and look) when the
library has anything in it, as schema version 12; plain backups stay
version 11 or lower and readable by earlier versions. "Your picture" is
not in backups: it is a file on this device (see below), and a restored
look that named one falls back to Midnight.

Kept on this device only, like `slidesTab` (in `AppState`, removed in
`exportBackup`, untouched by a restore, missing reads as the default):
`bibleEnterSends`, the Enter sends to the screens setting (default on),
`todaysPlan`, Today's plan (see Today's plan; no plan by default),
`slidesSort`, the Library's sort (`used` or `name`, default `used`), and
`lyricHistory`, earlier versions of Library items (see Managing the
Library).
Kept in memory only, with the app's controller: the
last passage sent or added to the plan and the last ten sent (`ScriptureMemory`).

What is showing now (the item, the slide, Black) is kept in memory only
(`LyricsController`): it is not saved, so a restart starts with no
lyrics on the screens. Ending a service leaves the library and the slide on the screens as they are; lyrics can be shown
with no service at all.

## Snapshots

A new optional field, `lyrics`, is added to the picture each kind of
screen gets, only for the screens ticked under **Send to**:

| Send to | Gets `lyrics` |
|---|---|
| Second screen (phone/tablet: **This screen**) | the second screen window, its copy on Live, host full screen, the stage simulator |
| Web screens | web Stage displays (`/api/state`, stage role only) |
| Stage screens | paired phones and tablets showing the stage |

The LED sign never gets it, and the countdown and every other field are
still sent as before. The field:

```json
"lyrics": {
  "v": 1, "key": "<item>:<slide>:<black>", "kind": "song",
  "label": "Verse 2", "text": "...", "reference": "", "title": "", "detail": "",
  "bg": "mountain_dusk", "dim": 70, "size": "m", "align": "center",
  "motion": true, "chip": "12:34", "chipOver": false,
  "passage": "Zechariah 1:9-10 · KJV", "shown": "verses 9-10", "beyond": true
}
```

`passage`, `shown` and `beyond` are optional, sent only for a looked-up
Bible passage (`beyond` only past the passage). An older screen ignores
them and draws `reference`, which names the verses showing ("Zechariah
1:9-10 · KJV"), under the same `text`, so it shows the right words on every
slide, only without the two-part footer. Verse numbers still travel in the
`text` as raised digits, as they always did. Web screens are given them by
`webLyrics`, and their page draws the footer as the app does.

`shadow` (optional boolean, the look's Drop shadow) is sent in the `lyrics`
field and in `standby`. A screen that does not know it keeps the lighter single
shadow it always drew; a screen given a snapshot without it draws the shadow.
Web screens are sent `shadow` by `webLyrics` and toggle a `noshadow` class.

`black: true` replaces the slide fields while Black is on. `chip` is the
time left, only while a service runs and the countdown chip is on.
`bg` is a drawn design's id, `photo:<id>` for a bundled photo, or
`custom:<name>` for "Your picture"; the second screen also gets
`picture`, the file's path on this computer.

`StageSurface` has one hook: when `lyrics` is present and no quick
message is showing, it draws `LyricStage` (`lib/lyrics/lyric_stage.dart`)
instead of the countdown. A quick message to a stage screen still wins,
so the speaker always sees it. An older paired phone or web page does
not know the field and keeps showing the countdown, as if Stage screens
were unticked. **Clear lyrics** removes the field, so every screen goes
back to exactly what it would show without lyrics: the countdown, the
clock, a cue, the end screen or black. (Since 0.40 a group showing Slides
shows its standby screen after Clear when one other than Countdown is chosen,
in a separate optional `standby` field: see Standby screens, Panic and Go
back.)

## Rendering (`lib/lyrics/`)

- `LyricStage`: background, then the Dim layer (black at `dim`%, not on
  Linen, whose words are dark), then the words, then the countdown chip.
  Words are white with a drop shadow (see Drop shadow, below) and near-black
  with none on Linen. The size is the largest that fits (S, M or L sets the most it
  may be), found by measuring: every line fits across without a word
  being broken and the whole fits the height. Each typed line stays one
  line when that costs at most a fifth of the size; otherwise a long line
  wraps into lines of nearly equal length. Verse numbers are drawn in
  gold with the font's own numerator figures (`numr`), small and raised
  (Roboto has no raised 4 to 9 as characters). Nothing is clipped or
  scaled out of shape: the size search goes down as far as it must
  (words never overflow on any shape of screen), and a last `FittedBox`
  guards against any overflow at all. Slides cross-fade, except with
  reduced motion.
- **Drop shadow** (`LyricInk.shadowFor`, the `shadow` look setting, on by
  default): two layers on every run of words the stage draws (song lines, Bible
  text, raised verse numbers, footer, announcement title, body and detail, the
  standby words and the church name under the logo; not the countdown chip, cue
  band or clock): a wide soft one (black 70%, 0.35% of the stage width down,
  blur 2.1% of the width) that lifts the words off the picture, and a tight,
  darker one (black 93%, 0.17% down, blur 0.46%) that keeps the edges crisp on
  a bright part of it. Both are fractions of the width, so every screen looks
  the same. The earlier single shadow (65%, 0.2%, 1.2%) was too faint on bright
  photos. The web page draws the same two layers in `cqw` units. Off draws no
  shadow at all. **Dark words on Linen never get one**: a light halo on pale
  paper cannot be seen and a dark shadow only smudges, so the helper line says
  so. The operator's preview, the slide cards and the Next box use the same
  stage, so they follow the switch.
- A Bible slide's footer is one line with two parts: the passage asked for
  on the left, what is showing on the right; where both do not fit side by
  side at the chosen size, the second goes under the first (`LyricBlock.aside`).
  A slide from an older host has only the reference, drawn alone as before.
- With the countdown chip showing, a Bible slide sits `.08 × width − padding`
  lower, so its first line (often a full one on a slide of several verses)
  never touches the chip. Songs and announcements keep their room.
- The same sizing in the web page's script, measured in the browser.
- The picker groups them as Designs (12), Nature (16), People (7) and
  Your picture, and shows the small copies, never decoding full HD.
- `lyric_backgrounds.dart`: the twelve drawn designs as painters, drawn
  from the mockup's shapes on a 160 × 90 grid and stretched to the
  screen, and the web page draws the same shapes on a canvas. Gentle
  motion: slow zoom, drift, colour shimmer, twinkling stars, rising
  embers. Off with Still, with the app's Reduced motion, and in the
  browser with the system's reduced motion.

## Pictures on screens

- **Bundled photos**: 23 (`assets/lyrics/photos/*.jpg`, 1920 × 1080 at
  JPEG quality 80, about 6.5 MB in all with their 320 × 180 picker copies
  in `thumbs/`, from the photo research set; 16 under Nature and 7 under
  People, in silhouette or from behind), each with a CC0 or public-domain entry in
  `assets/lyrics/photos/credits.json`, listed in the app under
  Lyrics › Background › Photo credits and in `docs/LYRICS-PHOTOS.md`).
  Screens get them by name: paired phones and the second screen have the
  same files; web screens fetch `/lyrics/photo?id=…` from the host.
- **Your picture**: picked with the same picker as the church logo
  (Android's document picker, the Windows file window), made upright and
  at most 1600 px on its longer side, and kept in the app's data folder
  (`lyric-picture.jpg`; one at a time). It reaches the second screen (by
  its path on the same computer), host full screen, the simulator and
  web screens (`/lyrics/picture` on the host). It is **not sent to paired
  stage screens in phase 1**: they show Midnight instead, and the panel
  says so under the background picker.

## Keys

On the Lyrics page, while no text field has the keyboard and no window
is open on top: **→**, **Space** or **Page Down** next slide; **←** or
**Page Up** previous; **Esc** clear lyrics; **B** black (again to bring
the slide back). Live's own meanings of Space, B and → (pause and next
segment) apply only on Live, so they never clash: on the Lyrics page
those keys never touch the timer, and on Live they never change a slide.
**P** is Panic and **Backspace** is Go back (see Standby screens, Panic and
Go back below); like the others they do nothing while a text box has the
keyboard, so a P or a Backspace typed into the sermon title is only typing.
**N** is Next in plan (see Today's plan): it puts the next item of the plan on
the screens, and does nothing at the end of the plan.
The Library's own keys (Up, Down, Home, End, Enter, F2, Delete, Ctrl+A,
Ctrl+Z) are under Managing the Library; none of them clashes with these.
The page shows its keys in the line under the slides, and under the
words of each of the four buttons on a computer. Space on a focused row
that folds open opens or closes it instead (see The Slides page).

## Scripture search and Today's plan

A search box on the Slides page finds verses as the operator types, by
reference or by words, entirely on the device, and puts a verse on the
screens in one or two taps. Code: `lib/domain/bible_search.dart` (the
index and the search, plain Dart), `lib/lyrics/scripture_search*.dart`
(the box, its results, the phone sheet) and `lib/lyrics/todays_plan.dart`,
`plan_panel.dart` and `plan_paste.dart` (see Today's plan).

### One box or two

One box. The box at the top of **Library** searches the Library and the
Bible together, because mid-service the operator knows what they want,
not which shelf it is on: "amazing" and "john 3 16" go in the same place.
Results are grouped, **Library** then **Bible**; when the text reads as a
reference the Bible comes first and the Library group (if anything in it
matches) follows. At most four Library lines show, with "Show all N".
While a search is under way the Library column grows from 280 to 400
wide so verses read on a few lines, and the library list is replaced by
the results; Esc (or the clear button) brings the list back. The phone's
Library sheet (the picker under the preview) keeps its old Library-only
box.

### The index

Built from the parsed `Bible` (so from any translation in the
`CSTBIBLE` format; `BibleSearchIndex.build(bible)` knows nothing else
about a translation, and a result is a passage by book, chapter and verse,
so it can be shown in another translation later). Tables, all typed
lists: each verse's words as small numbers (about 790,000 words), for
each distinct word the verses that have it, a sorted list of the words as
spelt (for typing the start of a word and for typos), and a book, chapter
and verse number per verse. It holds about 6.6 MB in memory for the KJV
beyond the Bible text itself, counted from the sizes of those tables, and
nothing is added to the app download: it is built at run time from the
bundled `kjv.txt.gz`.

`ScriptureIndex.load()` reads the asset on the main isolate and does the
unzipping, parsing and indexing in `Isolate.run`, the first time the
Slides page opens (so it is ready by the first keystroke), then keeps it
for the session; the parsed Bible is handed to `BibleLibrary` so verses
are not parsed twice. While it builds the box says "Preparing search…"
and finishes the search by itself when the index arrives. It is not
cached on disk: building takes about a second, and a cache file would have
to be kept in step with the Bible file. Numbers are in the test output
(`test/domain/bible_search_test.dart`); see the pull request.

### What a search does

1. **A reference** (`interpretReference`, the one place that calls
   `parseBibleReference`, `bibleBookOf` and `bibleBookGuesses`; it reads
   misspelt books, "john 3 v 9", spoken numbers, and shows "Showing John
   3:16" when a spelling was corrected; a book that could be several
   becomes the chips): `John 3:16`, `john 3 16`,
   `joh 3`, `1cor13 4-7`, `psalm 23`, ranges and cross-chapter ranges.
   A chapter shows the whole chapter first and then each verse; a lone
   verse number narrows as it is typed (`john 3:1` shows 1 and 10 to 19,
   `john 3:16` shows 16); a range is one passage. A trailing `:` or `-`
   (still typing) is ignored. A bad reference says what is wrong, in the
   words the editor uses ("There is no chapter 40 in John: it has 21
   chapters."). The start of a book's name offers the books as chips, in
   alphabetical order (`jo`: Job, Joel, John, Jonah, Joshua); tapping one
   completes the box.
2. **A name** such as "the Lord's Prayer" or "the Beatitudes" (a table of
   23, `namedPassages`) puts that passage first.
3. **Words**, in any order. The last word is a prefix while the operator
   is still typing (until they type a space). Words in quotes must be
   next to each other in that order. A word that is nowhere is set aside
   with a note ("No verse has “xyzzy”; showing the rest of your words.")
   as long as another real word matches. A word that is not in the
   Bible but is a letter or two away (one slip from four letters, two
   from eight; a swap of two letters counts as one) matches the nearest
   words. Common words are not dropped but weigh a quarter as much, so
   "in the beginning" works; a query of nothing but common words
   finds nothing (too many verses to be of any use).
4. **A book first narrows**: `rom faith` searches Romans only. This is how
   Old Testament, New Testament and a single book are chosen; there are no
   extra controls. It applies when the first words are a whole book name
   or a short form that is not also a common word in the verses (so "the"
   does not mean Thessalonians), and when nothing is found inside the
   book the words are searched everywhere ("mark my words").

Ranking, best first, and within each by weight, then canonical order:
the reference; a named passage; the words as an exact phrase; all words
near each other (within about twice the number of words); all words
anywhere; the same two with a misspelt word; and, only when fewer than
five verses have all the words, verses with all but one. Within a tier a
verse scores the sum of its words' rarity (rarer words count more, exact
words more than longer words they begin or typos), a little more for a
shorter verse, 35% more when it opens with the phrase, and 50% more if it
is one of 79 very well known verses (`popularVerses`, e.g. Psalm 23:4
before the other verses of Job that say "shadow of death"). Ties go to
canonical order.

### Archaic and modern forms

Both the verses and the query go through `stemWord`, so one word is one
key: a small table of old words and the modern words they stand for
(`archaicForms`, about 100 pairs: thee, thou, ye, thy, thine, hath, doth,
saith, spake, unto, upon, shalt, wilt (and will, folded into shall),
art, wast, wherefore, whosoever, alway, yea, mine, which and whom (folded
into who), brethren, and irregular verbs such as gave, took, came, saw,
knew, made), then plain endings (-s, -es, -ed, -ing, -eth, -est) taken
off and a final e dropped. So believeth, believes, believed and believe
are one word, and so are loveth/loves/loved, cometh/comes/came,
maketh/makes/made. A short list of words that only end like verbs
(honest, harvest, priest, this, Jesus) keeps its ending.

What this does not do: it knows no synonyms (hearken is not listen,
"anxious" is not "careful", "disciples" does not find "teach"); it cannot
tell a noun from a verb (will the noun and will the verb are one word); it
joins words that happen to fold together (hates and hat); it does not
know that "on" and "upon" are different from "in"; it does not fold
British and American spellings except by the typo rule (labour and labor
are one letter apart, so labor finds labour only when nothing else
matches); and modern translations' wording is not searched, only the
KJV's. "Which" and "who" are one word, so a search for "who" also finds
"which".

### Today's plan (0.40)

The Ready tray (found passages waiting to be sent) became **Today's plan**:
the ordered list of what is going on the screens in this service. Songs,
announcements and saved Bible passages are added from Library rows (the
plus button on a row; once in the plan it shows a tick and does nothing);
a Bible passage found by search is added wherever the page used to "ready"
one (Ctrl+Enter, the small button on a result, a tap or Enter with
Enter sends to the screens off). With the setting on, Enter or a tap only
shows the passage (see "Enter, follow-on typing and Recents"): it is not
put in the plan. A thing is in the plan once:
adding a song or passage that is there leaves it where it is. A plan holds
40 things; a full plan lets go of the first one already shown, else the
first.

Code: `TodaysPlan` (`lib/lyrics/todays_plan.dart`, a `ChangeNotifier`, one
per app controller kept in an `Expando`), `PlanEntry` and `TodaysPlanData`
(`lib/domain/lyrics_plan.dart`, plain Dart), the page's parts in
`lib/lyrics/plan_panel.dart`, the paste box in `plan_paste.dart`.

```dart
TodaysPlan.of(controller).addReady(reading, source: 'search', heardAs: null)
TodaysPlan.of(controller).addLibrary(item)
```

An entry is either a Library item (by its id, so editing the song changes it
in the plan; a deleted item drops out) or a passage found by search that is
not in the Library (its verses are copied in, as the tray's were). `source`
is `search`, or `listening` for a suggestion from the verse listener, which
also passes `heardAs`; the row shows "Suggested while listening · heard as
“…”". Sending a passage also records it in `ScriptureMemory`.

**A row** is one line (`PlanRow`, `lib/lyrics/plan_panel.dart`), left to right:
the six-dot handle (a computer), its number (a tick once done), the kind's
icon, the title over one grey line (what it is: a song's credit and slide
count, an announcement's detail, a passage's first words; "Suggested while
listening · heard as “…”" for a suggestion from the listener; "On the screens
· …" or "Done · …" in front), the NEXT tag, then **Move up**, **Move down**, a
**⋮** menu and **Send** (the word, a compact filled button: its first slide,
through the same `LyricsController` path as a Library slide; a passage goes
through `showTransient`). The controls are always there, not only under the
pointer, and never wrap under the words: the title (and the grey line) give
way with an ellipsis, and the whole title is the row's tooltip. The menu's
button and Send keep their text size to at most 1.3 times, so large text grows
the words, not the buttons; at text larger than 1.3 the rows may take two lines
of words, the kind's icon is left out on a narrow phone and NEXT goes in front
of the grey line.

Where the row has less than about 350 logical pixels (more with large text:
a phone upright), Move up and Move down leave the row and are the first two
lines of its **⋮** menu (Tab still reaches them there; a press and hold still
drags the row). A 1366 wide laptop has room for all of them at ordinary text.

The row's **⋮** menu (`plan-more-N`): for a Bible passage **+ next verse**
(the next chapter's first verse at a chapter's end), **Whole chapter**,
**Save to Library** (as Bible verses, once; the line then reads "In
Library" and is off) and **Remove from the plan**; for a Library item **Edit**
(it opens the item's editor, as Edit above the slides does) and **Remove from
the plan**. Remove says so with an Undo. The menu is a `PopupMenuButton`, so
Tab reaches it, Enter or Space opens it, the arrows move and Enter chooses.
**+ next verse** and **Whole chapter** change the passage that was asked for
(its title, the footer's left side, where "beyond" starts and what Fill the
screen may take) and keep the slide showing; Next past the end only looks at
the following verses and never changes the passage. Extending a passage that
is on the screens keeps its slide and gives the screens the new words.

A row is dragged from anywhere on it: a mouse presses and drags at once (a
plain click does nothing, and the buttons on the row stay buttons), a finger
presses and holds first, so a swipe still scrolls the page. While held, the
row is a small lifted card of the finish's own material and nothing behind it
changes (`dragProxy`, shared with the Programs editor's segment list).

**The plan's menu**: the **⋮** at the top right of the heading holds **Paste
the preacher's references…**, **Save as a sermon…** (only while the plan has a
Bible passage to keep) and **Clear the plan** (with Undo). It is there while
the plan has items. An empty plan has no menu and keeps a visible **Paste the
preacher's references** button under its explanation instead, so someone new
to it can find it. The offer to clear a plan from an earlier day (below) stays
in view above the rows, not in the menu.

**Marks**: the row on the screens is outlined in the accent colour and says
"On the screens"; a row that has been on the screens is **done**: dimmed,
with a tick in place of its number. `LyricsController` tells the plan
whenever anything goes up (`TodaysPlan.markShown`), so a song shown from the
Library counts too. The row Next in plan would send is tagged NEXT; a row is never both done and
NEXT.

**Stepping through the plan**: Next, Space and the arrows do what they did
(a song stops at its last slide; a passage walks on one verse at a time past
its end, as Bible passages on the screens says). They never jump to the next
item of the plan by themselves. The next item is offered instead:
**Next in plan: <title>** (the first thing in the plan panel on a wide page; in the
bar along the bottom on a phone, or the first thing in the plan where the
bar has no room: a phone on its side, large text), and the **N** key and a
Commands entry do the same. "Next in plan" is the first item after the one on
the screens that has not been shown yet; when there is none after it, the first
one not shown yet anywhere in the plan (so a skipped item is still offered);
and when nothing from the plan is on the screens, the first one not shown yet.
Done items are skipped, so what it offers is never done. When everything has
been shown the button says **End of the plan** and is off (the N key and the
Commands entry do nothing); an empty plan shows no button. Sending a done item
by hand still works, and while it is showing it is "on the screens", not done.

The mockup carries on to the next row
with Next; the owner's brief asked for a deliberate step instead, because a
walk past a passage's end and a song's last slide are both easy to overshoot.

**Paste the preacher's references**: opens a box. The text is read by
`parseReferenceList` (`lib/domain/bible.dart`, on top of
`parseBibleReference`): pieces are separated by semicolons, new lines and
commas (a comma between two numbers is "3,16", chapter and verse, so it does
not separate); each is read as the search box reads a reference, with its
abbreviations, "v." and "vv." and a spelling it can put right; a leading
bullet or "1." and a trailing translation or "ff" are ignored; a piece of
only numbers carries on from the one before ("John 3:16, 18", "John 3:16; v.
18-20", "Rom 8:28; 4:1-3", "Psalm 23, 24"). The preview lists every line: a
tick and the passage as it will be shown (with "You typed …" when that
differs), or a cross, the line, and what is wrong in the words the search box
uses; each is checked against the Bible (a chapter that is not there is a line
not understood). Add puts the understood ones on the end of the plan, in
order, and says how many were already there. **Save as a sermon…** in the plan's
menu (shown while the plan has a Bible passage) keeps its passages
as a sermon in the Library, one slide each; see Sermons and the slide editor.

**One service**: the plan is for one service, kept in memory while the app is
open and saved on this device only (`AppState.todaysPlan`: removed in
`exportBackup`, untouched by a restore, a missing or odd value reads as no
plan, one bad entry is dropped and the rest kept), after every change, so a
crash or restart in the middle of a service gets it back. It remembers the
day it was started (the local day of its first item). **The rule**: when a
service is running that started on a later day than the plan, the plan
offers to be cleared ("This plan is from Sunday 22 Nov. Start fresh for
today's service?" with **Clear the plan** and **Keep it for today**). It is
never cleared by itself, never offered while no service runs (a plan made the
evening before is safe), and never for a Quick timer. **Clear the plan**
(also always in the plan's menu) and removing one item both say so with
an Undo.

On a phone the plan is a card under the picture (so what is on the screens is
the first thing seen, and the plan a short scroll down); its rows show all of
them. A long plan on a wide page scrolls inside its panel (at most half of the
window's height) so the slides below it stay in reach, and the row that has
just gone on the screens scrolls itself into view.

A passage found by search that is not in the Library has no Edit button
(nothing to edit); a song, announcement or saved passage has.

### Keys and Commands

On the Slides page, **/** or **Ctrl+F** puts the keyboard in the box (on
a phone with a keyboard, opens the sheet); Ctrl+F also from inside it.
In the box: **Up** and **Down** move the highlight, **Enter** chooses the
highlighted result (a Bible passage is **shown on the screens** and kept
under Recent, not added to Today's plan, or with the setting Enter sends to
the screens off, added to Today's plan; a Library line
is selected), **Ctrl+Enter** does the other of the two for a passage (and
sends a Library line), **Esc** clears the box; a second Esc (box empty) hands
the keyboard back to the slides, so the arrow keys work without a click (and
it never clears the slide on the screens: that is the third Esc). After
Enter on a passage the box is emptied and keeps the keyboard, ready for
just a verse number. Tapping a result does what Enter does, and the small
button on it does the other (a playlist icon, "Add to today's plan, without
showing it", with the setting on; the play button, "Send now", with it off,
where a second tap soon after the first also sends, as before). **Search the
Bible** is in Commands under Go to. Neither key clashes with an existing
one (`/` was unused; `?` is Shift+/). Before 0.40 Enter put a passage in
the Ready tray and Ctrl+Enter sent it; the setting brings that back.

### Phone

The Slides page starts with a search field. It opens a full-height sheet
(its own box, results below, the keyboard above them); tapping a verse
does what Enter does (shows it, or adds it to the plan with the setting off) and
closes the sheet, the button on it does the other. The Enter sends setting,
a hint about typing just a verse and the recent chips are under the field on
the page and in the sheet; Today's plan sits under them, with its empty
state telling how to add things and a Paste the preacher's references button.

### Known weak spots

- Modern wording that is not the same word ("plans to prosper you",
  "do not be anxious", "God-breathed") finds nothing: the KJV does not
  say it.
- A short typo-ed word (four letters) can match a different short word
  ("kwpt" finds "kept").
- With a book name as the first word, a query that was meant as words
  but has a word that is a book ("acts of faith") searches only that
  book; if the book has no match the words are searched everywhere.
- Very common phrases return many equally good verses; the 79 well-known
  verses are lifted, the rest follow canonical order.

## Bible passages on the screens (0.40)

Code: `lib/domain/scripture_flow.dart` (plain Dart), `lib/app/lyrics_controller.dart`,
`lib/lyrics/scripture_memory.dart`.

### Verses per slide

One setting for the whole app, in the Look row (`LyricsLook.versesPerSlide`,
saved and in backups with the rest of the look; Fill the screen by default).
It cuts a looked-up passage of the bundled Bible: an item of kind
`scripture` that has `verses` and the version `KJV` (`bundledBibleCodes`) is
a `ScripturePassage`; pasted text and verses of any other translation keep
`scriptureSlides`. Search results sent, the plan, and passages saved in the
Library all go through the same cut. No cut crosses a chapter.

- **Fill the screen** takes as many whole verses as the budget holds, never
  past the end of the passage asked for. **One verse**, **Two**, **Three**
  take that many (the last slide takes what is left).
- **The budget**, decided once by counting and not by each screen measuring:
  the main slides screen (16:9) at the smallest text size (S), 7 lines of
  38 letters, counted by wrapping the slide's words (with their raised
  numbers) word by word at 38 letters (`budgetLines`, `fillLines`,
  `fillLineChars`). Why those numbers: at S the words get 86% of the width
  and, under the footer, 7.07 lines of 1.22 spacing of 4.5% of the width; the
  King James text averages about 40 letters a line in Roboto, so 38 leaves
  a little over. Checked by measuring: every one of the 23,102 slides that
  Fill makes from all 1,189 chapters, 3 lines and more, fits at S or larger
  on a 1920 × 1080 screen (`test/lyrics/scripture_stage_test.dart` repeats
  it on a large sample). With the countdown chip showing the room is a
  third of a line shorter (see Rendering), so a full 7-line slide is then set
  about 4% under S. Every screen shows the same verses for the same
  slide; one of another shape (4:3, an upright phone, an ultra-wide strip)
  scales the words to fit, as all slides always have.
- **A verse too long** for the budget (Esther 8:9 is 15 lines) is split at
  its punctuation into the fewest parts that fit and are of about the same
  length ("verse 9 · 1 of 3", slide label "Esther 8:9 (1)"); in One verse as
  well as Fill. With Two or Three, verses stay together as asked and the
  size scales down.
- **Changing it** while a passage is on the screens keeps the slide holding
  the verse the old slide started with: the controller keeps a verse as its
  place (`anchor`), not a slide number, so the slide on the screens is found
  again in whatever cut is current.

### Walking past the passage

`ScripturePassage.step` moves one slide at a time through the cut. Past the
last slide Next goes on **one verse at a time** (`Bible.verseAfter`: the rest
of the chapter, the next chapter, the next book, to the end of Revelation)
and Previous before the first slide the same way (`verseBefore`, to Genesis
1:1, where there is nowhere to go). A long verse beyond is split into parts
the same way. Walking back to the passage's edge verse puts its last (or
first) slide up again. The Bible is read from `BibleLibrary.peek`, started
when a passage is shown, so Next never waits; with it not yet read the walk
stops at the ends. The slide cards still jump to any slide of the passage; no
card is lit or dashed while a verse beyond shows.

The footer, on every screen, says the passage asked for and what is
showing:

| Left (`passage`) | Right (`shown`) |
|---|---|
| `Zechariah 1:9-10 · KJV` | `verses 9-10`, `verse 11` |
| `Zechariah 1:9-10 · KJV` | `verse 2:1` (a chapter other than the passage's) |
| `Zechariah 1:9-10 · KJV` | `Malachi 1:1` (another book) |
| `Esther 8:9 · KJV` | `verse 9 · 1 of 3` (a part of a long verse) |

For a passage over several chapters the chapter is always shown. On the
operator's page the line under the preview says the same ("Zechariah
1:9-10 · verse 11") and a second line says **Beyond the passage you asked
for** while a verse past it shows; Live's line says "(beyond the passage)".
Slides and timer shows the slide's own verses ("Zechariah 1:11 · KJV") and the
next verse as what comes next.

### Enter, follow-on typing and Recents

- **Enter sends to the screens** (`AppState.bibleEnterSends`, default on,
  this device only): Enter or a tap on a passage in the search results
  shows it on the screens and keeps it under Recent, and does not add it to
  Today's plan (`ScriptureSearchController.choose`); Ctrl+Enter or the small
  button adds it to the plan without showing it. A passage shown this way is
  a `shownPassage` (`showTransient`, like a plan row's): its slides are in
  the middle column, Next and Previous walk it, and the Slides header has
  **Add to plan** (under the Library picker on a phone). Once it is in the
  plan it has its row, with next verse, whole chapter and Save to Library,
  and the row says it is on the screens without the screens changing. A
  passage that is in the plan already is sent from there. Off is the
  0.39 behaviour (Enter or a tap adds it to the plan, Ctrl+Enter or the
  play button adds it and shows it). Songs and announcements in the results are chosen with
  Enter and sent with Ctrl+Enter as before.
- **Follow-on typing** (`followOnReference`). With a last passage (one sent
  or added to the plan by search, the plan, a chip or a saved passage put on the screens)
  and a text that is only digits as `18`, `18-20`, `4:2` or `4:2-5`
  (a trailing `-` or `:` while typing is ignored), the search runs for that
  verse in the last passage's book (and its first chapter, for a bare verse
  or range), and the box says "Showing John 3:18 · after John 3:16-18". It
  applies only when that verse and range exist, so a hymn number such as
  250 or a verse past the chapter's end is searched as it always was; words,
  and anything with a book name in it, never take it. The Library's matches
  are still listed under the verse (a song called "Hymn 18" is one tap
  away), but the passage is the highlighted line.
- **Recents**: the last ten passages sent, newest first, each once
  (`ScriptureMemory`), as chips under the box (when the box is empty); one
  tap does what Enter does (shows the passage, or adds it to the plan with
  the setting off). A small x on each chip (a tooltip, reached with Tab)
  takes that one off, and **Clear** on the RECENT line empties them all and
  also forgets the last passage, so a bare verse number has nothing to follow
  and the hint about it goes; the message has Undo. Memory
  only: an app restart starts empty (the plan, unlike Recents, is saved).

## Standby screens, Panic and Go back (0.40)

What the screens showing Slides show after **Clear**, a key that puts a
safe screen up at once, a way back from a mistake, and a box showing what
**Next** will put up. Code: `LyricsController` (`lib/app/lyrics_controller.dart`),
`StandbyStage` (`lib/lyrics/standby_stage.dart`), `stageStandby` and
`stageResolveStandby` in `lib/domain/lyrics.dart`, the Standby row, the
safety row and the Next box on the Slides page (`lyrics_page.dart`,
`slides_parts.dart`).

### The choice

`LyricsLook.standby`, one setting for the whole app, saved with the look
(and so in backups with the Look settings, which a backup carries when the
library has anything in it): `logo`, `welcome`, `clock`, `countdown` or
`sermon`. Left out of the saved look while it is `countdown`, and a
missing or odd value reads as `countdown`. **Countdown is the default
because it is what the screens did before Standby existed** (the group's
own timer, nothing sent), so saved data and old backups behave as they
did; the mockup began on Logo. It applies to every group whose screens
show **Slides**. A group showing **Slides and timer** keeps its timer: the
timer is that screen's standby, and a confidence monitor should not lose
it. The LED sign never shows slides and is not touched.

- **Logo**: `AppState.churchLogo` (Church profile; a 256 x 256 PNG). With
  none set the chip is disabled, with a note saying to add one in Settings
  › Church profile, and Logo falls back as Panic does without its first
  step: the sermon title if one is typed, else Welcome
  (`LyricsController.standbyShown`).
- **Welcome**: "Welcome to" over the church name from Church profile; with
  no name, "Welcome" over "We are glad you are here."
- **Clock** and **Countdown** are not new widgets: a screen turns the
  snapshot into the one it would show for the time of day
  (`stageResolveStandby`, which the flip clock then draws as it does for
  Show clock), or leaves the countdown as it is.
- **Sermon title**: one line typed in the Standby row, kept **in memory
  only** (`LyricsController.sermonTitle`): it is this Sunday's, and a
  restart starts without one. (The mockup's was a fixed string.) With
  nothing typed the choice shows Welcome. A screen showing it follows the
  typing.
- All of them sit on the current Slides background and Dim, size and
  motion (`standbyAsSlide` turns the standby into a slide of that look, so
  `LyricStage` draws the words; the logo is drawn over the same
  background). Black stays black: Black over a standby, and Black off again
  brings the standby back.

### State and what clears it

`LyricsController` keeps whether the screens are standing by (`_standby`),
the screen Panic chose (`_panic`) and the typed title, in memory with the
rest of what is showing. Clear, Panic, and a slide that leaves because it
was deleted put the screens on standby; any slide put up takes over
(and forgets Panic's choice, so the next Clear shows the Standby row's
choice). Clear is for a slide or a panic screen: with nothing up the
button is off as before. **Show it on the screens now** in the Standby row
puts the choice up with nothing showing, to try it.

### Panic (P)

Replaces whatever is on the screens, a slide, Black or a standby, with the
safe screen. **What it shows is chosen** (`LyricsLook.panic`, a key of
`panicChoices`, one setting for the whole app saved and backed up with the
look as the Standby choice is; left out at the default, so old saved state
and old backups read as Automatic):

- **Automatic** (the default): the logo if the church has one, otherwise the
  sermon title if one is typed, otherwise Welcome (the owner's order).
- **Logo**, **Sermon title**, **Welcome**, **Clock** (the time of day, drawn
  as the Clock standby is) and **Black** (the Black every screen already
  knows; the Black button is lit too, and Black again, or Go back, brings
  the screens back).
- A choice that cannot be shown (Logo with no logo, Sermon title with none
  typed) **falls back exactly as Automatic does**, so Panic never puts up
  an empty screen (`LyricsController.panicShown`); the chooser's note says
  so ("Logo cannot show yet, because no logo is set. Panic shows Welcome
  instead, as Automatic does.").

Where to choose: **press and hold Panic** for about half a second (a touch,
or the mouse button held), or **right-click** it, to open **Panic shows**
under the settings strip (on a phone, a sheet from the bottom) without
changing the screens and without firing Panic when let go; a short press
still fires it. Or the **Panic (P) shows** row of the Standby section. The
Panic button's tooltip says it can be held. P and the Commands entry use
the choice. No new snapshot field: Clock goes as the Clock standby does and
Black as Black does, so a screen of an older version shows what it shows
for those today. The button is in the strip of four, and in Commands. It
does not fire while a text box has the keyboard.

### Go back (Backspace)

A history of the last 30 states of what is on the screens (slide, place in
a passage, a verse past it, Black, standby and Panic's choice), recorded by
every change to what is showing: a slide put up, Next and Previous, Clear,
Black and Panic. A change that leaves everything as it was (Clear with
nothing up, Next on the last slide) is not recorded, and a change made of
others (a passage sent from the plan, which picks the passage and then the
slide holding the verse) is one entry. Go back restores the last state;
a state whose song was deleted, or whose slide Verses per slide no longer
has, is passed over to the one before. Memory only.

### What Next will show

`LyricsController.upNext` is what `Next` does, without doing it: the next
slide of what is on the screens (`nextSlide`, which is the same step
Next takes, so a verse past the end of a Bible passage is included and
marked "Beyond the passage you asked for"), or with nothing up the first
slide of the song or passage chosen in the Library, which is what Next
starts. The box draws it small with `LyricStage` and says its name; with
nothing to show it says so in plain words. (The mockup's "next row of
Today's plan" is out of scope: there is no plan here.)

### Snapshots

A new optional top-level field, `standby`, beside `lyrics` and only for a
group showing Slides while nothing is up:

```json
"standby": {
  "v": 1, "kind": "logo", "church": "Grace Chapel Kampala",
  "logo": "<base64 PNG>", "sermon": "...", "clock": "10:25",
  "bg": "mountain_dusk", "dim": 70, "size": "m", "align": "center", "motion": true
}
```

`kind` is `logo`, `welcome`, `sermon` or `clock`; `sermon` is sent only for
the Sermon title, `clock` (the host's time as it writes it) only for Clock,
`logo` only for Logo and only when the church has one. Countdown sends no
field at all. A slide, or a quick message to the stage, covers it
(`stageStandby`), and a cue shows over it where the group shows cues, as
over a slide. **An older screen does not know the field and keeps showing
what it showed before**: the countdown, as if the Standby choice were
Countdown; every other field is exactly what it was (tested by feeding the
snapshot with and without the field).

- **The logo** travels in the picture to this computer's second screen and
  the screens in this app (the same process) and to paired phones, only
  while Logo is up and only when the logo is no more than 150,000
  characters (the pairing message holds half a megabyte), else they draw
  the church name. Paired phones are sent it with every picture while it
  shows (a few tens of kB a second on the local network).
- **Web screens** are sent a slide (`webStandby`: the same background, the
  words, and for Logo a `logo` flag and a `logoKey`), and the page fetches
  the picture from `/lyrics/logo?v=<key>&token=…`, like a photo, so the logo
  is not in every poll. The page draws it over the background with the name
  under it. Clock becomes the page's own flip clock and Countdown its own
  countdown, as for any other snapshot. The web page is served by the host,
  so it is never an older version.

## Managing the Library (0.40)

The Library column is for running a library of hundreds of songs, as the
owner put it, "a very efficient, professional and clean way of managing
songs, scriptures and announcements". Code: `lib/domain/lyrics_library.dart`
(plain Dart: what the list shows, earlier versions, the library file and
the merge), `lib/lyrics/library_list.dart` (the rows, the tools, the bulk
bar, the questions and the actions), the Library parts of
`lib/lyrics/lyrics_page.dart`, and the editor (`lyric_editors.dart`).

### The list

- One scroll: the search box, the tabs and the tools go up with the list,
  and the rows are built only as they come into view
  (`CustomScrollView` with `SliverList.builder`), on the wide page and in
  the phone's sheet.
- **Tools**, one row: **Sort: Last used** (most recently on the screens
  first, then most recently saved: the order the list always had, and still
  the default) or **Name**, kept on this device (`slidesSort`); an undo
  button while there is something to undo (on a phone the message at the
  foot of the page is under the sheet); **Select** (or **Done**); and a menu
  with **Import songs and files…**, **Paste several songs…** and **Export the
  library…** (see Importing songs).
- **Pills**, one row that scrolls sideways: **Archived and expired · N**
  (only while there are some) and one per tag. Tags narrow the list and
  must all match. The mockup's switch "Show archived and expired" is this
  pill, to keep the column short. Not remembered.
- **A row**: the kind's icon, the title (two lines at
  most), a line with what it is, an announcement's dates, and "used 16
  Nov" (`LyricsLibrary.lastUsed`, recorded whenever an item goes up), then
  small marks: Archived, Expired 8 Nov or Starts 3 Dec, and the tags. An
  archived or out-of-date row is faded. The plus button adds it to the
  plan (a sermon goes whole); the menu has Edit, Duplicate, Archive or
  Unarchive, Delete….
- **Search** (the box at the top) looks at the title, credit, words,
  section names, verses, tags and a sermon's slides, in every kind. Like
  the tabs it leaves out archived and expired items unless the pill is on
  (as in the mockup).
- **Speed.** `libraryView` is one pass and a sort. Each item works out its
  search text in small letters once (`LyricItem.searchText`; items never
  change, a change makes a new one) and which pairs of letters it has
  (`letterPairs`, 676 bits), so a search passes over every item lacking one
  of the query's pairs without reading its words. The page keeps the last
  result for the same library and query (`LibraryBrowse.view`), since it is
  built every second while a service runs. With a thousand hymn-length
  songs the median search and sort is about 0.6 ms in a test's unoptimised
  build (`test/lyrics/library_scale_test.dart`, which requires under 4 ms, a
  quarter of a 60 Hz frame, leaving the rest for building and drawing). No
  debounce is needed. `LyricsLibrary.byId` is indexed, and `AppState.copy`
  shares the library instead of writing it out and reading it back at each
  save.

### Changing several at once, and Undo

Select (or Shift+click, Ctrl+click, Ctrl+A in the list; a long press on a
phone) shows tick boxes and a bar: **Add to plan**, **Add tag**,
**Duplicate** ("… (copy)"), **Archive** or **Unarchive** (when every ticked
row is archived), **Save as a sermon…** (when Bible verses or sermons are
ticked), **Export** and **Delete** (asks first). In select mode a tap
ticks. Each change is one save (`LyricsController.changeLibrary`) and is
said with **Undo**; the last 20 are kept in memory (`LibraryUndo`), and
Ctrl+Z, the undo button and **Undo the last Library change** in Commands
take back the newest. Undo of a delete puts the items back with when each
was last used; Undo of Add to plan takes the entries out of the plan.
Deleting one row (its menu, the editor, the Delete key) asks and then has
Undo too, instead of "It cannot be undone".

### Keys

While the Slides page or the list has the keyboard and no text box does
(and no button or folding row, which keep Enter and the arrows): Up and
Down move a ring through the list (Home and End to the ends; with Shift
they tick), Enter chooses the row (ticks it in select mode), F2 edits it,
Delete asks and deletes the ticked rows or the row with the ring, Ctrl+A
ticks every row shown, Ctrl+Z undoes. Tab reaches the list as one stop
(`Library list`). The ring scrolls into view; a row not built yet is
reached by jumping near it first. The slide keys (→ Space ← Esc B P N
Backspace) are unchanged and work as before: Up and Down were free.
The keys line under the slides adds "↕ library · F2 edit".

### Songs in sections

`sections` (name and words, each name once whatever its capitals, at most
40) and `order` (section names; empty means as listed). Slides walk the
order (`songSectionSlides`): each section's words are cut by
`parseSongSlides` with the section's name as the label, so a blank line
inside a section still starts a new slide. **Most lines on a slide** (As
typed, 2, 3 or 4) shares a long section evenly (six lines at most four:
three and three). A song saved before sections has no `sections` and its
`words` are cut exactly as before, four lines then the rest included.

The editor shows any song in sections. For a song saved as words they are
read with `splitSongSections`, but the song is kept as its words, exactly,
until a section is changed, so opening and saving an old song changes
nothing. Pasting into the one empty box of a new song splits it at once;
**Split into sections** does it for a box that holds several parts.
`splitSongSections`: blank lines part the sections, a heading names one, a
part with no heading is the next Verse, a part that repeats one already
there word for word (or a heading again with no words, "Chorus" at the end
of a hymn) plays that section again in the order. **Order of play**: a chip
for each time a section plays, with × to take it out, and a chip per
section to add it to the end; **Play in the order above** empties it. Save
is in the editor's bar (a round button on a phone) as well as at the foot.

**The same title**: saving a song, announcement or set whose title (any
capitals) is another one's of the same kind asks: **Open the one there**
(the editor of that one, nothing saved), **Save anyway**, or Cancel.
Re-saving an item under its own title does not ask. Bible verses do not
ask: the same passage in two translations is usual.

**Edit during the service**: the editor's words are its own until saved,
so the screens never change while typing. On save (`LyricsController.save`)
the slide on the screens stays on the same section, the same time it
plays (the second Chorus stays the second Chorus), or else the same slide
number. A passage keeps its verse, as before.

### Earlier versions

Each save over an item (an edit, a bulk change, a Replace on import) keeps
the version before in `AppState.lyricHistory`: five per item, 200 in all,
the oldest going first, and a save that changed nothing is not kept.
**Device only** (removed in `exportBackup`): five copies of a thousand
songs would make a backup several times larger, and a backup already
carries the library as it is. **Restore an earlier version** at the foot
of the editor lists them ("Saved 21 Nov, 09:15", with the title if it was
different); **Restore** puts one in the editor, says so, and changes
nothing until Save (which keeps the current one in turn).

### Announcement dates

`from` and `until`, each optional, local days. Before `from` the item is
"later" (Starts 3 Dec), after `until` "expired" (Expired 8 Nov)
(`LyricItem.windowOn`); either way it is hidden with the archived ones,
labelled when shown, and can always be sent: nothing checks the dates on
the way to the screens. The editor has **Show from** and **Until** buttons
with the app's date picker and a × each.

### Sets (0.40), now sermons

A set was `kind: set`, on the Bible verses tab: a named list of passages.
Since 0.41 a set is read as a sermon (see Sets become sermons below), and
**Save as a set** is **Save as a sermon…**.

### The library file

`exportLibraryFile`: JSON, `type: church-service-timer-library`,
`schemaVersion: 1`, the items as saved (no last used, no earlier versions,
no look), through the app's own export, as programs are exported
(`DevicePort.exportFile`: the save window on Windows), named
`slides-library-2026-11-30.json` (or `…-3-items.json` for ticked rows).
**Import songs and files…** takes it (see Importing songs): the file is read
(`readLibraryFile`; a newer schema, a backup or another file says so and
changes nothing) and its items are checked beside everything else chosen, a
clash being the same id or the same kind and title (`libraryClashes`), each
with Skip, Replace (the one here takes the file's contents and keeps its id,
so Today's plan still finds it; it is kept as an earlier version) or Keep
both (added under a new id). Everything else is added (a new id when its own
is taken). One Undo takes the whole import back. A library file
chosen in Programs › Import says where it goes.

### Older versions of the app

Since a 0.39 app cannot keep what it does not know (it would read a song
without its sections or tags and save it again without them, and drop a
set), the saved state is written as **version 18** and a backup as **schema
15** whenever the library uses tags, archived items, sections or an order,
announcement dates, a set or 3 lines on a slide
(`LyricsLibrary.usesNewShape`). An earlier version refuses both with its
usual messages and changes nothing (a saved state it cannot read is held,
not overwritten; a backup is refused before anything is replaced), the
way state version 17 and backup schema 14 were handled. A library without
any of it is saved as version 17 and backed up as before, so nothing
changes for a church that does not use them. Version 15 is newer than 14,
so a restore keeps a stock end screen as 14 does.

## Sermons and the slide editor (0.41)

One editor for sermons and for announcements of several slides, from the
approved mockup (the owner accepted every recommendation in it). Code:
`lib/domain/slide_deck.dart` (plain Dart: the slides, their look, how they
fit and are cut into continued slides, and what the screens are sent),
`lib/lyrics/slide_editor.dart` (the editor), `lib/lyrics/deck_stage.dart`
(how a screen draws a layout; `LyricStage` hands a slide with a `deck`
part to it), and `LyricsController` (moving on by itself).

### Data

`LyricItem.deck` is the list of `DeckSlide`s: a `layout` (`title`,
`details`, `bullets`, `text`, `quote`, `verse` for a Bible passage,
`picture` for Picture with caption) and every field any layout has
(`heading`, `sub`, `date`, `time`, `place`, `points`, `text`, `who`, `ref`
and, for a Bible passage, `passage`, the looked-up verses copied in as a
set's were), `reveal` (points one at a time) and `look`, the choices for
that slide only. Changing the layout keeps every field (`withLayout`):
words a layout does not show are listed in the editor as kept, and words
move over only where the new layout would be empty (Text or Quote words
become points a sentence each; points become words).

`DeckLook` is `across` (left, centre, right), `upDown` (top, middle,
bottom), `size` (smaller, normal, larger), `heading` (gold, white, lime,
sky, rose: a fixed palette that reads on every background) and
`background` (Mountain dusk, Midnight, Forest mist, Sunrise or Black, drawn
backgrounds every screen has). Each is null for no choice: a slide's
choice is over the item's (`LyricItem.deckLook`), and the item's over the
Slides page's look (its background and Centre or Left; Normal, gold and
middle otherwise). Reset clears a slide's own.

A **sermon** has `title`, `by` (the speaker), `detail` (date or series),
tags, `speakerOnSlides` and its deck. An **announcement** keeps `from` and
`until` and has `auto`, `seconds` (3 to 120, default 8) and `loop`. Each new
field is left out of the saved item at its default.

**Announcements saved before 0.41** have no deck: they are their title,
words and line under them, as one slide drawn exactly as before. The editor
shows one as a single Text slide (`deckOf`: heading the title, the words,
the line under them as the small line under the words). On save
(`deckSettled`) an announcement of one Text slide whose heading is its
title, that fits on one slide, has no choices of its own and does not move
on by itself, is saved in the old form; anything else is saved as slides.

### Fit, the floor and continued slides

The words of these layouts are drawn at fixed sizes, as fractions of the
stage width at 16:9 (`DeckSizes`: words 4.2%, 4.8% or 5.6% for Smaller,
Normal, Larger; headings 5.7%, 6.2%, 6.8%), the mockup's. **Smaller is the
floor (`deckFloor`), the same for every church** (the owner's choice): no
screen draws these words smaller. The host decides once what fits
(`deckParts`), by measuring the words with a table of the bundled Roboto's
letter widths and wrapping them word by word in the room a 16:9 screen has
(86% by 45% of the width), with a little to spare at each line's end, so
the count is never fewer lines than a screen draws. A Bullets slide that
does not fit at its size carries on between points; Text and Quote at the
end of a sentence (a sentence too long for a slide is cut at commas, then
between words). The continued slides are named "…, continued" ("Continued"
with no heading); a quote's last slide has who said it, the others end in
"…". The split is part of the slides the item makes, so the editor's strip,
the operator's cards and marks, every screen and every snapshot show the
same one. A screen of another shape takes the sizes of the width it would
have at 16:9 at most (4:3 and an upright phone have more height for the
same width), and shrinks only as far as it must and never below the size
the slide was cut for. Title, Title and details and Picture with caption
do not carry on.

**Points one at a time** (`reveal`): a part of a Bullets slide is one step
with the heading alone and one more for each point; each step is a slide
of the item, so Next, Previous, Go back, Save during the service and the
Next box work as for any slide, and the label says "point 2 of 3". Every
step lays out all the part's points and hides those not shown yet (their
room is kept), so the heading and the points up never move; the picture
is keyed on the part, not the step, so only the new point fades in. The
operator's slide cards and marks count the steps as one slide (a card
shows it with all its points, a tap starts it from the heading). Earlier
points stay bright (the owner's choice).

### On the screens

A slide's picture field carries, besides what every slide has: `kind`
(`announcement`, or `scripture` for a Bible passage slide), `title`, `text`
and `detail` as an older screen draws an announcement (the heading, the
points as "• " lines, the words, the small line or who said it), `corner`
(the speaker's name, never on a Title slide, which carries it), and `deck`:
`layout`, `part` (which slide and part, for the cross-fade), `heading`,
`sub`, `date`, `time`, `place`, `points`, `shown` (points shown so far,
left out when all are), `text`, `mark` and `more` (a quote's opening mark
and "…"), `who`, `caption`, `size`, `ink` and `upDown`. `bg` and `align`
are the slide's own when it chose them (`align` may now be `right`; an
older screen draws it centred). A Bible passage slide is a Bible slide as
before, with the slide's background and across. **An older paired screen
or a screen of 0.40 ignores `deck` and `corner` and draws the words as an
announcement**: readable, only without the layout. Web screens are sent
`deck` checked (`webDeck`) and draw the layouts in the page's script.
Slides and timer shows the slide's words, and as what comes next the point
that appears next.

### Moving on by itself

The host counts (`LyricsController.autoLeft`, a one-second timer), so
every screen moves at once. It runs while an announcement with `auto` is
on the screens and not Black, and stops at its last slide unless `loop`,
which starts again from the first (Next and Previous by hand loop too).
Every change of slide, by hand or by itself, starts the count again, so a
Next by hand is never followed at once by one by itself; Clear, Black,
Panic and another item stop it. The pane's Next box says "Next slide by
itself in 5 s".

### The editor

Full page, as the song editor: the bar (Back, the title, Undo, a menu with
Restore an earlier version and Delete, Save), the item's own fields on a
card, then at 1180 wide and more three columns: the strip (each slide drawn
as the screens draw it, its continued slides under it, a dot for a slide
with its own look; reorder by dragging or with the arrows, copy, delete
with Undo, + Add a slide), the slide's layout buttons and fields (the lines
meter and the continued notes for Bullets, Text and Quote), and the
preview with its parts, **Preview as the screens will show it** (every step
in turn, Next, Previous, Stop, and for an announcement that moves on by
itself the count), the **This slide only** / **Every slide** look and
Reset. Narrower it is one scroll: the strip as a sideways row, the preview,
the form. Keys in the strip: Up and Down (or Left and Right) choose, Alt
with them moves, Home and End, Delete, Enter to the first field; Ctrl+Z
anywhere but a text box undoes; in the preview Space and → step, ← back,
Esc stops. A Bible passage is looked up as it is typed, with the search
box's reader (`Bible.read`), in the King James Version, and cut by the
app's Verses per slide. Picture with caption has **Choose a picture…**
(see Pictures as slides); with none chosen the editor shows a stand-in and
the screens the caption alone. Leaving with changes asks first (see The Save button).

### Sets become sermons

A set (`kind: set`) is read as a sermon (`LyricItem.fromJson`) of one
Bible passage slide per passage, no title slide (the owner's choice), with
its id, title, tags, archive state and save time; its earlier versions are
read the same way, its last used is kept by id and so is its place in
Today's plan. Its slides are exactly the set's (each passage cut by Verses
per slide, as Bible slides). Storage is not rewritten: a sermon of only
Bible passages, with nothing of a sermon's own (`setShaped`), is saved as
the set it was, so a library of sets is saved byte for byte as before and
an earlier version still reads it. Adding anything (a title slide, a
speaker) makes it a sermon.

### The Library and the plan

A **Sermons** tab between Announcements and All (the row scrolls sideways
when narrow), and **+ Sermon** after + Song and + Announcement in the add
row (all three fit at 1366 x 768; narrower the shorter words, then a wrap,
as before). Since **+ Picture** (0.41) the four take the shorter words at
1366 and 1920 too (+ Song, + Announce, + Sermon, + Picture), still one row;
the tooltips say the whole thing. A sermon's row: its icon, title, "Pastor Samuel · 9 slides ·
used 7 Dec"; in the plan "Sermon · Pastor Samuel · 9 slides". The plus adds
the whole sermon to the plan. **Save as a sermon…** (the plan's menu while
it has a Bible passage, and the bulk bar for ticked Bible verses and
sermons) asks for a title and makes a sermon of the passages, one slide
each (a sermon's own slides, from the bulk bar). After **Paste the
preacher's references**, **Make a sermon** does the same with the passages
understood. The **Sermon title** standby, and Panic's Sermon title, take
their line from the sermon on the screens or else the first in Today's
plan ("The Good Shepherd · Pastor Samuel"), else what was typed; the
Standby section then says so in place of the box.

### Older versions of the app

Saved state is **version 21**, a backup **schema 16** and a library file
**version 2** only when the library holds slides an earlier version would
lose (`LyricsLibrary.usesSlides`: a sermon that is not set-shaped, an
announcement of slides). An earlier version refuses them and changes
nothing, as for 20 and 15. Libraries without them are written as before
(19 or 20, 15 or lower, 1).

## Service templates, stage notes and printing (0.41)

From the approved mockup (the owner accepted every recommendation in it:
templates hold fixed items and slots; the default template is offered,
never applied by itself; notes on the item and on single slides; the live
note stays until cleared; notes are off on paper unless ticked; who leads
is optional and used only on paper and in the text; segment labels now,
"songs belong to a segment" later). Code: `lib/domain/plan_templates.dart`
and `lib/domain/plan_print.dart` (plain Dart), `PlanEntry` in
`lib/domain/lyrics_plan.dart`, `lib/lyrics/plan_templates_ui.dart` (the
boxes and the Service templates page), `lib/lyrics/plan_print_page.dart`,
`lib/lyrics/plan_pdf.dart` (the PDF, with the `pdf` package the reports
already use) and `lib/lyrics/live_note_parts.dart` (the pane's parts).

### Templates

A `PlanTemplate` is an id, a name, `isDefault` and its rows
(`TemplateSlot`: `kind`, `itemId` for a row that is the same every week,
else `label`, and `segment`), at most `planLimit` (40) rows and 50
templates, a name of at most 40 letters. They live in
`LyricsLibrary.templates` (saved key `lyrics.templates`, left out while
empty), because their fixed rows are Library items: they are in backups
and in a whole-library file (a library file with ticked rows carries no
templates). At most one is the default; a template read from a file never
is, and one whose name is already here is left out. Fixed items follow the
import's merge to their ids here (`mergeLibrary` returns `ids`,
`importedTemplates`); one that did not come in becomes a slot.

- **Starting** (`TodaysPlan.startFrom`, `planFromTemplate`) replaces the
  plan, with Undo; a fixed item no longer in the Library becomes a slot of
  its kind. `TodaysPlanData.from` keeps the template's name for the line
  "From Sunday morning · 2 slots are still empty" under the heading.
- **The empty plan** offers **Start from <default>** (filled button) and
  **Other templates…** (or **Start from a template…** with no default)
  beside **Paste the preacher's references**. With no templates the empty
  plan reads as before.
- **Saving** (**Save this plan as a template…**): the name ("My service",
  or the template the plan came from), and per row two chips, **Same every
  week** (only for a Library item) or **Choose each week** with its slot
  label. Suggested: an announcement is the same every week, the rest
  slots under their slot's label or the kind's name
  (`templateSuggestion`); a passage found by search is a slot ("Bible
  reading"). **Make it the default for new plans** is ticked for the first
  template. A name already used is refused.
- **Service templates…** (the plan's menu, and the Start box) is a page:
  the list (rows, "4 to choose each week", DEFAULT, a menu: Start a plan
  from it, Rename…, Duplicate, Set as the default / Not the default,
  Delete, each with Undo) and the shape of the chosen one.

### Slots in the plan

`PlanEntry` gained `slotKind` and `slot` (a template's slot: kept once
filled, so it can be emptied again and keeps its label), `note`,
`slideNotes` (by the slide's place as the operator's cards count it, a
point shown one at a time being a step of its slide), `lead` and
`segment`. Each is left out of the saved entry while empty, and read on
its own (a bad one is dropped, the row kept). An empty slot
(`isEmptySlot`) shows "Choose a song" in the accent colour with
"Opening song · not chosen yet" under it, a border in the accent colour and a
**Choose** button in place of Send; Next in plan skips it. **Choose**
lists the Library's items of that kind (not archived), last used first,
with a search box; one already in the plan is shown but cannot be chosen.
A filled slot's menu has **Change song…** and **Empty this slot** (with
Undo). A Library item deleted from a filled slot leaves it empty, not
gone.

### Adding from the Library

**Add from the Library** (`plan-add`, `_AddFromLibrary` in
`lib/lyrics/plan_panel.dart`) is a full-width button under the rows, and under the
buttons of an empty plan. It opens the same chooser a slot uses
(`_ChooseDialog`, `showAddFromLibraryDialog` in `plan_templates_ui.dart`) with
no slot: every kind, not archived, expired or not yet due, last used first, a
search box (title, credit and words) and a row of kinds narrowing the list
(`plan-add-kind-song`, `-scripture`, `-announcement`, `-sermon`, `-picture`,
`-all`; only kinds the Library holds are offered; one row that scrolls
sideways on a phone). A row for something already in the plan reads "In the
plan" and is off; otherwise it reads **Add**, and choosing it closes the box
and adds it at the end through `TodaysPlan.addLibraryWithUndo`, with "Added
“X” to today’s plan." and Undo. Enter in the search box takes the first row
that can be added.

A full plan (`planLimit`, 40) lets go of its first entry already shown, else
its first (`TodaysPlan.letGo`), as it always has. The box says so before the
choice ("Today’s plan holds 40 things. Adding one lets go of “X”."), the
message after says so too, and Undo (`addLibraryWithUndo`'s `undo`) takes the
addition back and puts that entry back where it was. On a short window (a
phone sideways) the box leaves out its explanation, and at large text on one
the kinds as well. The wide page takes `planAddRowHeight` off the box the rows
scroll in, so the slides under the plan stay where they were.

### Starting with empty slots

Starting the service from Live (`startFirst` in `lib/live/live_actions.dart`:
the **Start first segment** button on every layout, and the same command in
Commands) asks first when Today's plan has empty slots
(`confirmEmptySlots`, key `empty-slots`), after the question about starting
before a scheduled time. The title counts them ("1 slot is still empty", "4
slots are still empty"), the text names up to three and then "and N more"
(`emptySlotsList`): “Opening song”, “Worship song 1” and “Sermon” have nothing
chosen yet. Empty slots are skipped on the screens. **Start anyway** starts
and remembers that for this service (`TodaysPlan.startedAnyway`, by the
session's id, kept in memory only), so an **Undo start** and a second start do
not ask again; another service asks again. **Fill them first** goes to the Slides
page and, through `PlanFocus`, scrolls to the first empty slot's **Choose**
button and puts the keyboard on it. Closing the box (Escape, a tap outside)
does nothing. **Fill them first** has the keyboard to begin with, so Enter
never answers **Start anyway**. On a phone the two buttons are stacked.

No plan, or no empty slot, asks nothing. Nothing starts a service by itself: a
start time (`startsAtWall`) only drives the pre-service countdown, a paired
phone cannot start (`PairedCommandBridge` has no start), and the Quick timer,
the test service and practice have no plan. So there is no automatic start to
leave unblocked; if one is ever added it must not call `confirmEmptySlots`,
and should say what `slotsToWarnAbout` returns in a note instead.

### Stage notes and the live note

**Stage note…** in a row's menu: a line for the whole item and one per
slide (100 letters each). `LyricsController.stageNotes` gives the notes of
the plan row on the screens (the item's, and the slide's by card), and
`confidenceField` sends them as `notes: {item, slide}` (each only when
set) in the `confidence` field, which only groups showing **Slides and
timer** get. The monitor draws them in a box with a gold rule under the
words, two lines each at most, and fits the words to the room left; the
pane shows them under the status line (nothing at all when there are
none, so the pane does not grow).

The **live note** (`LyricsController.liveNote`, at most 80 letters, in
memory only) is typed in the pane (a box and Send, under the buttons;
Enter sends) and stays until **Clear the live note**. `ScreensController.decorate`
adds `liveNote: {v: 1, text}` for a group showing Slides and timer, or a
countdown or clock group that shows cues (and the operator's own stage
preview and simulator); never for a group showing Slides, whatever its
cues. `StageSurface` draws it as a gold band across the top ("FROM THE
OPERATOR" over the note, two lines at most, sized to the screen as a 16:9
screen of its size has it; upright, to the width), and whatever the screen
shows takes the rest of the height. The web page draws the same band
(`renderLiveNote`, the `--ln` height moves the slide, the monitor and the
countdown down) and the notes under the monitor's words. The live note is
not a quick message: it does not cover the screen, needs no service and
no paired screen, and does not end with the segment. An older paired
screen or web page ignores both fields; everything else in the picture is
exactly as before (a test compares the field with and without notes).

At 1366 x 768 with a service running the pane still fits without
scrolling: the preview is 256 wide there (it was 336, then 312) to make room
for the live note's box and the Notice bar under it. With stage notes showing the pane may scroll a little.

### Print or share the plan

**Print or share the plan…** in the plan's menu opens a page: the choices
(`PlanPrintOptions`: **A4** / **Letter**, **Order of service** / **With
full words**, **Stage notes** off, **Who leads** on, **Planned times**
(only when the program loaded has a start time and a row is under one of
its segments; on the first row of each segment), **Church banner** (the
banner picture, else the church's name in capitals) and **Large print**
(half as large again), a name box per row for who leads, **Print**, **Save
as PDF** and **Share as text**) beside a picture of the page. The choices
are remembered while the app runs. `planSheet` turns the plan into rows
(kind, title or "Not chosen yet", the line under it: a song's first line,
an announcement's first words, a sermon's speaker, a passage's reference),
`createPlanPdf` lays them out (`pw.MultiPage`, so a long words copy goes
over pages; it says how many) and the page draws the same sheet in Flutter
on white paper, with a dashed line where the PDF's pages end. Print uses
the printer's own page size (`DevicePort.printServicePdf`, as the service
sheet does); Save as PDF goes through `shareFiles` (the share sheet on
Android, a Save window on Windows). **Share as text** shows plain text with
WhatsApp's stars for bold and a **Copy** button (`planShareText`); notes
are in it only when ticked.

### Program segments

**Program segment…** in a row's menu (while the program loaded has
segments) puts a row under one by name; the row's grey line starts with
"Worship · 10:10" (`segmentStartTimes`: the planned start of the first
segment of that name, counted from when the service started or is set to
start; no time when neither is known), and a template keeps it. It is a
label only; nothing moves on with the segment yet.

### Older versions of the app

Saved state is **version 22** when the library holds a template or Today's
plan uses a slot, a stage note, who leads, a segment or a template's name
(`LyricsLibrary.usesTemplates`, `TodaysPlanData.usesNew`); a backup is
**schema 17** and a library file **version 3** when they hold templates
(the plan is never in a backup). An earlier version refuses them and
changes nothing, as for 21, 16 and 2. Without any of it everything is
written as before.

## Pictures as slides (0.41)

From the approved mockup ("Pictures, videos and notices on the screens",
the Pictures and Standby tabs; video, the scrolling notice and the bottom
band are not part of this). Code: `lib/domain/slide_picture.dart` (plain
Dart: the picture, where it goes on a screen, the files' names),
`lib/lyrics/slide_pictures.dart` (the files on this device, made once;
where each screen finds them), `lib/lyrics/picture_stage.dart` (how every
screen draws one), `lib/lyrics/picture_controls.dart` (Fit or Fill, the
point that stays in view, the three screens, the heavy-file note) and
`lib/lyrics/picture_editor.dart` (a picture of the Library).

### Data

`SlidePicture`: `id` (`p` and 16 hex letters of the SHA-256 of the kept
copy, so the same picture added twice is one file and a new picture is a
new name to every screen), `w` and `h` (the kept copy's size), `fit`
(`fit`, the default, or `fill`), `sides` (`soft`, the default, or `black`)
and, with Fill, `fx` and `fy` (0 to 1, the point that stays in view). Each
choice is left out at its default; an odd value reads as the default, and
something that is not a picture is not one (the slide then shows its
words).

- **A picture of the Library** (a **Pictures** tab between Sermons and
  All, and **+ Picture**, which opens the file window first and the editor
  with the picture; nothing opens if no file is chosen): `kind: picture`,
  a name (`title`, the file's name to begin with) and
  `picture`. Tags, archive, earlier versions, Today's plan, templates,
  Duplicate, Export and Import work as for any item. It makes one slide
  (label "Picture"): `kind: announcement`, `title` its name, and `pic`.
  Its row: "Picture · wide (3:2)" (`slidePictureShape`: square, wide or
  upright, with 16:9, 3:2, 4:3, 5:4, 2:1 or 21:9 when it is near one).
- **Picture with caption** (`DeckSlide.picture`): the picture of that
  layout, kept when the layout changes as words are. The slide carries
  `pic` beside its `deck`; with no caption its `title` is the item's, so
  an older screen draws a name rather than nothing.
- **The Standby picture**: `LyricsLook.standbyPicture` and
  `standbyPictureName` (the picked file's name), with a sixth Standby
  choice and a seventh Panic choice, `picture`. With no picture chosen,
  Picture falls back exactly as Automatic does (logo, sermon title,
  Welcome), for Standby as for Panic, so the screens are never empty.

### The files

Picked with the app's picker (`DevicePort.pickSlidePicture`: the Windows
file window or Android's document picker, as the logo and Your picture
are), decoded at screen size (the codec's sampling, never the whole
file), made upright and metadata-free, at most 1920 px on its longer side,
JPEG (PNG when it has see-through parts). Files up to 30 MB and 100
megapixels are taken (the logo's picker stays at 5 MB). On Windows it is
Dart (`slidePictureFrom`), on Android `ChurchBanner.readSlidePicture`;
both also say the picked file's size, for the heavy-file note.

`SlidePictureStore` keeps it in the app's data folder, `slide-pictures/`:
`<id>.img` (the copy), `<id>-soft.img` (the soft copy: the picture at most
160 px, blurred and darkened to 55% once, when it is added) and, only when
the copy is too large for one pairing message, `<id>-pair.img` (at most
1280 px, then 960, JPEG at the best quality of 82, 70 or 55 that fits).
**Nothing is blurred or shrunk while a service runs**: a screen draws the
soft copy stretched over the empty sides and the picture at about the size
it shows it (`ResizeImage`, the smallest of 256, 512, 1024 or 2048 px that
covers it), both plain images: no layer, filter or shadow per frame (the
finish rule, and the owner's 3rd-gen Core i5 with integrated graphics).
At each start the files of pictures nothing shows any more (not the
library, its earlier versions or the Standby picture) are removed, but not
after a saved state that could not be read.

**A heavy file**: a kept copy over 1.2 MB (usually a photo saved as PNG).
It shows the same on the screens, so it is not refused: the editor says
so, as the mockup says a heavy video, with **Make it lighter** (JPEG 85,
see-through parts on black: a new file and id, the choices kept) and
**Keep it as it is**.

### On the screens

`StageSurface` and `LyricStage` are unchanged in shape: a slide's `pic`
field (`SlidePicture.toJson`) is drawn by `SlidePictureView` when the
screen has the file (`stagePicture`), else the slide's words as before.

- **Fit** shows the whole picture centred, its own shape, with the soft
  copy (or black) where the shapes differ; **Fill** covers the screen,
  `slidePicturePlace` putting the point in view exactly as CSS's
  `object-fit: cover` with `object-position` does.
- A picture of the Library and the Standby picture are full screen: not
  dimmed, no words; the countdown chip stays when it is on.
- Picture with caption: a 16:9 box 62% of the width (78% with no
  caption; of a 16:9 screen's width at most, as the deck's sizes), rounded
  a little, the picture in it with Fit or Fill, on the slide's background
  and Dim, and the caption under it at 4.6%.

**How the bytes travel, and the limits:**

| Screen | Gets |
|---|---|
| This app (previews, cards, full screen, simulator) | the files in the data folder by id |
| This computer's second screen (another copy of the app) | `pic.path` and `pic.softPath`, the files' paths |
| Paired phones and tablets that list the `pictures` feature | a `picture` message `{id, data, soft}` once per connection, before the first snapshot that shows it: the copy when its base64 is at most 360,000 characters, else the `-pair` copy, and the soft copy when both fit in 460,000 (the message holds 512,000 bytes); kept in memory, the 12 most recent |
| Web screens | `pic` checked by `webLyrics`; the page fetches `/lyrics/slide?id=<id>` (and `<id>-soft`) with its token, only for a picture the library shows |

The Standby picture goes in the `standby` field as `kind: welcome` with
`pic`: a screen of an older version shows Welcome. **An older paired
screen or web page** does not know `pic` and draws the slide's words: a
picture's name, a caption (or the item's title), Welcome. A newer phone
draws the words too until the picture arrives, then the picture.

### The pane and the Standby section

While a picture is on the screens, **Shape on the screens · Fit · soft
sides** under the status line opens Fit or Fill below the strip (a pane
section like the others; Esc closes it). Each change is saved with the
item (`LyricsController.setShownPicture`, for a picture or the Picture
with caption slide showing), so every screen changes at once; a drag is
saved when it ends. The Standby section, with Picture chosen for Standby
or Panic, has the file (name and shape, **Choose a picture…** or
**Change…**) and the same Fit or Fill; the note says it is shown as it is,
not dimmed, with no words.

### Backups and Library files

A backup carries `data.pictures` (id to the kept copy in base64), only
the pictures the library and the Standby picture show, as many as fit in
16 MB (smallest first; the export says how many were left out, and a slide
whose picture is missing shows its words). A restore keeps them as files
before the library comes back (one whose bytes are not its id is left
out). **Export the library** carries the pictures its items show, and
**Import** keeps them first.

### Older versions of the app

Saved state is **version 23**, a backup **schema 18** and a library file
**version 4** only when pictures are used (`LyricsLibrary.usesPictures`: a
picture item, a Picture with caption slide with its picture, the Standby
picture, or Picture chosen for Standby or Panic; for a library file, an
item that shows one). An earlier version refuses them and changes nothing,
as for 22, 17 and 3. Without pictures everything is written as before.

### Not in this

More than one Standby picture. Dropping a file on the window and rotate
and crop came after (see "Rotate and crop" and "Dropping files on the
window" below). Video is the next section.

## Videos as slides (0.41)

From the same approved mockup, its video half: a video of the Library,
the controls on the screens pane, the heavy-file warning and the video
Standby. Owner's decisions: the light route (the platform's own player,
no libmpv or media_kit), ordinary MP4 with H.264 up to 1080p30 checked
when added, the PC decodes a video once, sound kept but off, Play once
ends on the last frame, one video at a time, phones and web screens get
the first frame. Code: `lib/domain/slide_video.dart` (plain Dart: the MP4
check, the video, where it is in its playing), `lib/lyrics/slide_videos.dart`
(the files on this device, the first frame kept once),
`lib/lyrics/video_stage.dart` (the player port, which screens play, how
one plays), `lib/lyrics/video_player_port.dart` (the only plugin calls),
`lib/lyrics/video_controls.dart` (Repeat and Sound, Play/Pause/Restart and
the time left, the heavy-video note, picking), `lib/windows/video_frame.dart`
and `android/.../SlideVideos.kt` (the first frame).

### A video is a picture first

A video of the Library is a **picture item** (`kind: picture`) whose
`picture` is the video's **first frame**, kept exactly as a picture is
(`SlidePictureStore.keep`: the copy, the soft copy, the pairing copy), with
`video` beside it. So Fit or Fill, the soft sides, the Pictures tab,
Today's plan, templates, earlier versions, Export and Import, paired
phones, web screens and backups all work as they do for a picture, and
every screen that does not play the video draws its first frame. The
Standby video is the same: `LyricsLook.standbyPicture` is its first frame
and `standbyVideo` the video (read only with its picture).

`SlideVideo`: `id` (`v` and 16 hex letters of the SHA-256 of the file's
length, its first and its last megabyte: a gigabyte file is not read
whole, and a new file is a new name), `ms`, `w` and `h` (the size the
screens show, turned upright), `fps`, `loop` (off: Play once), `sound`
(off), `heavy` (taken although the check warned) and `audio: false` when
the file has no sound track. Each is left out at its default. Its slide
is the picture's (label "Video", `kind: announcement`, `title` its name,
`pic` the first frame) with `vid`, which is not part of `toJson`.

### The check

`readMp4` reads only the boxes at the top of the file and the `moov` box
(the table of contents, wherever it is: phones write it at the end), never
a frame: `mvhd`, and in each `trak` `tkhd` (size on the screen and the
turn from its matrix), `mdhd` (time scale, length), `hdlr` (`vide`,
`soun`), `stsd` (the format: `avc1`/`avc3` is H.264, with the profile
from `avcC`) and `stts` (samples over time: frames a second). `mp4Check`:

- **Refused**, in plain words with what to do: not an MP4, sound only,
  protected (`encv`), not H.264 (H.265, AV1, VP9, MPEG-4 Part 2), an
  H.264 profile other than Baseline, Main, Extended or High (High 10 and
  the like, which graphics chips do not decode), no length (saved for
  streaming), no size.
- **Heavy**, taken with a warning: larger than 1920 × 1080 either way up,
  or more than 30 frames a second (29.97 is 30). The editor shows the
  mockup's box: "Sunrise 4K may stutter on this computer · It is 3840 ×
  2160 at 60 frames a second…", **Use it anyway** (the note goes) and
  **Remove it** (nothing is added). The row says "may stutter here".
- Then the **first frame** is read: on Windows with Media Foundation's
  Source Reader through FFI (`mfplat`, `mfreadwrite`: part of Windows, the
  same decoder that plays it), in an isolate of its own, converted to
  RGB32, cut to the checked size (a decoder may give 1088 rows for 1080)
  and turned by the track's turn; on Android with `MediaMetadataRetriever`
  (`OPTION_CLOSEST_SYNC` at 0, which turns it itself). A frame on its side
  is turned once more in Dart if the sides are swapped. **A video whose
  first frame cannot be read is refused**: this device could not play it.
  The size and the frames a second are the check's; the player is never
  opened to check.

### The files

`DevicePort.pickSlideMedia` (Windows: the file window offering JPEG, PNG,
WebP and MP4; Android: the document picker for `image/*` and `video/mp4`)
hands back a picture as `pickSlidePicture` does, or `{video, name,
sourceBytes, temporary}`. On Android the picker gives no path, so the
video is copied (on its own thread) into `slide-videos/` first, and moved
into place once checked; on Windows the original is copied there
(`.part`, then renamed). Files up to 4 GB. `SlideVideoStore` keeps them as
`slide-videos/<id>.mp4`; the same file added twice is one. At each start
the files of videos nothing plays (not the library, its earlier versions
or the Standby video) are removed, but not after a saved state that could
not be read. `SlideVideoFiles.has(id)` says whether a video's file is on
this device.

### Which screens play it

**This computer decodes a video once.** Only a screen under
`StageVideoPlayback(enabled: true)` plays: this computer's second screen
(the other copy of the app, `StageOutputApp`) always, and host full
screen only while no second screen is connected. The pane's preview, the
slide cards, the Next box, the editor and the simulator show the first
frame. `LyricStage` draws a full-screen picture with a `vid` field as
`StageVideoView` there: the first frame (with its soft sides) until the
player has a frame, then the player's texture in the same place with Fit
or Fill. Its key is the video's id only, so Fit, Fill, Loop and Sound
change it in place and never start it again.

| Screen | Gets |
|---|---|
| This computer's second screen, host full screen | `vid`: `{id, path, ms, loop?, sound?, play, at, t, n}`, only while the file is here; `pic` as for a picture |
| The previews, cards and simulator in this app | the same, but they do not play it: the first frame |
| Paired phones and tablets | `pic` (the first frame, sent once as any picture); never `vid` |
| Web screens | `pic` checked by `webLyrics`, fetched from `/lyrics/slide`; never `vid` |
| A screen of an older version | the slide's words: the video's name |

**One video at a time**: `StageVideo.holder` is the one view of this copy
of the app playing a video; another (a video Standby waiting while a video
slide fades out) shows its first frame, still, until the first lets go.

The player is behind `StageVideoPlayer` (`StageVideo.opener`, set in
`main` and `runStageOutput`; null in tests, where a fake stands in). The
real one is `video_player` with `video_player_win` on Windows (Media
Foundation's Media Engine, decoding in the graphics chip and handing each
frame to the engine as a shared texture) and ExoPlayer on Android. No
frame, and no position, passes through Dart: the view is rebuilt only
when the player opens, has its first frame, or the host's `vid` changes.

### Play, Pause, Restart and the time left

The host keeps where the video is (`VideoRun`: playing, `at` where it
last started or stopped, `since` the wall time it started, `restarts`),
counted by the computer's own clock to the millisecond
(`LyricsController.videoClock`; the second screen is on the same
computer). A video put up starts from the beginning, playing; Clear, Black
or another slide forget it, so putting it up again starts it again. The
`vid` field carries `play`, `at`, `t` (since) and `n` (restarts), which
change only when the operator presses something, so the screen is not
sent something new each second. The screen works out where it should be;
it seeks only when it opens more than 1.5 s into the video (the second
screen opened late), on Restart (`n`), and on Pause or Play to where the
host says. Played once, it ends on its last frame (the player stops
there; a screen opened after the end seeks to just before it), and the
pane says "Ended · on its last frame"; **Play** then restarts it. Loop
turned on or off keeps the place (`VideoRun.rebase`).

The pane, under the status line ("Sunrise · Video", and "no sound" or
"sound on" where a slide says its place): **Shape and playing · Fit ·
soft sides · plays once** opens Fit or Fill, **Repeat** (Loop, Play once)
and **Sound** (On, Off), each saved with the item; **Pause**/**Play**,
**Restart**, and "0:03 of 0:24" with "0:21 left", read once a second while
it plays. Between them, the position slider (below). "When it ends: Go
to Standby, Next in plan" is not here: the owner chose the last frame.

### Moving to a place

The mockup's position slider sits under Pause/Play and Restart, over the
time (`VideoTransport`; the held-value slider is `HeldSlider`, which
`PercentSlider` is made of too). Dragged, it shows the place it is held at
("0:12 of 0:24 · Jumps there when let go") and **nothing is sent until it
is let go**; then `LyricsController.seekVideo` moves the host's count
(`VideoRun.seek`: playing on from there if it was playing, still there if
it was paused or had ended; past the end is the end, its last frame, and a
loop goes round). The `vid` field's `at` and `t` change once, as on Pause
and Play, and each screen that plays it seeks its own player: the second
screen (another copy of the app) included. The arrow keys, once it has the
keyboard (Tab; a click leaves the arrow keys to the slides), step 5
seconds, each step sent. The knob and the time move once a second while it
plays, as the time did: no per-frame Dart work.

`StageVideoView` now puts a player moved to the end, or paused at the end,
on its last frame (a moment before the end) and still, where before it
would play on; and a screen that opens after the operator has paused or
moved the video (`at` past the start) is put exactly there, even within
the first 1.5 s. Paired phones and web screens show the first frame, as
before.

### Backups, Library files and another device

Videos are large: **a backup or a Library file never carries a video**,
only the item (its name, Loop, Sound, Fit or Fill) and its first frame,
which travels as any picture. Restored or imported on another device, the
video's Library row says **File not here**, the editor and the pane say
the screens show its first frame, still, and the second screen is sent no
`vid` (it shows the first frame), until the file is chosen again with
**Change file…** (a new id if it is another file; the choices are kept).

### Older versions of the app

Saved state is **version 25**, a backup **schema 20** and a library file
**version 5** only while a video is in use (`LyricsLibrary.usesVideos`: a
video of the Library or the Standby video; for a library file, an item
that is one). An earlier version refuses them and changes nothing, as for
24 and 19 (the scrolling notice's) and 4. A state that uses notices and a
video is 25, and its backup 20 still carries the notices (20 reads all
that 19 does). Without videos everything is written as before.

### Not checked on this computer

Playback itself needs Windows or Android: the screens, the second screen
and the pane are tested here with a fake player, and the MP4 check with
files made box by box in the tests. A video filmed upright is turned by
the Android player itself; on Windows, a player that reports the sides
swapped is turned a quarter in the view, but one turned upside down is
not.

## Rotate and crop (0.41)

In the picture editor of a picture of the Library (not a video), **Crop
and rotate** above Shape on the screens: the whole picture as it is
turned, the part that shows outlined in the accent colour with grips at
its corners and the middles of its edges and the rest dimmed (lines of
thirds while it is dragged); **Rotate** Left and Right, a quarter turn at
a time; **Crop** Free, 16:9 (the shape of a screen; its tooltip says so),
4:3 and Square; **Reset**. The box is dragged whole or by a corner or an
edge (held to the shape when one is chosen, about the opposite corner or
the middle of the opposite edge), stops at the picture's edges and is
never smaller than a twentieth of the picture or 32 px
(`pictureCropDragged`); the arrow keys move it a hundredth (Shift: a
tenth). Choosing a shape takes the largest box of it about the crop's
middle; turning keeps the same part of the picture in view and a chosen
shape (`slidePictureCropTurned`). A drag is handed over when it is let
go; the screens in the editor show it then.

### Data

Nothing is changed in the kept copy. `SlidePicture` has `turn` (quarter
turns clockwise, 0 to 3) and `crop` (`[left, top, width, height]`, 0 to 1
of the picture after its turn, to four places), each left out at its
default; a turn or crop that is not one reads as none, and a crop outside
the picture or too small is not a picture (the slide shows its words).
`aspect`, `shape`, `shownWidth` and `shownHeight` are of the part that
shows, and Fit, Fill and the point that stays in view work on it. A video
is never turned or cropped (`LyricItem.validate`). The editor's file line
says "1600 × 900 · cropped from 1920 × 1280 · rotated". Only the picture
editor offers it; the Standby picture and Picture with caption are drawn
turned and cropped if they ever are, but offer no crop yet.

### On the screens

**This computer's screens** (previews, cards, the simulator, host full
screen and the second screen, which is sent `path` of the kept copy and
`softPath` of the cropped soft copy) turn and crop as they draw:
`SlidePictureCut` lays the whole picture out at the size it would be,
turns it as it is laid out (`RotatedBox`) and cuts it to the box with a
plain clip, decoded at about the size it is drawn. A fixed transform and a
clip, never a layer: a cropped picture costs a frame no more than a whole
one.

**The copy of the part that shows** (`SlidePictureStore.makeShown`) is
made once, when the crop is saved, as a picture added is kept: under
`SlidePicture.shownId` (`p` and 16 hex letters of the SHA-256 of the
picture's id, turn and crop), `<shownId>.img` (JPEG 90, PNG when the
picture is PNG), `<shownId>-soft.img` (the soft copy of the part that
shows: the soft sides) and `-pair.img` when it is too large for one
pairing message. While a crop is chosen in the editor its soft copy is
made in memory only (`softPreview`); until the copy is here a screen uses
the whole picture's soft copy, blurred alike.

**Paired phones and web screens, of any version**, are sent the picture
as that copy (`SlidePicture.shownJson`: the copy's id and size, Fit or
Fill as they are, no turn or crop), so they draw it as any picture and an
older phone or page shows it exactly as a newer one. The copy is made then
if it is not here yet (`noteShown`, then `pairCopy` and `readShown`).

At each start the copies of the cropped pictures the library and its
earlier versions show are kept, others removed with the pictures; a copy
not here (a library restored or carried from another device) is made in
the background, and a restore or an import makes them before the library
comes back.

### Backups, Library files and older versions

A backup and a Library file carry the picture as it was added, with the
turn and crop beside it in the item. Saved state is **version 27**, a
backup **schema 22** and a Library file **version 6** only while a turn or
crop is in use (`LyricsLibrary.usesCrops`: a picture of the Library, a
Picture with caption slide or the Standby picture turned or cropped; for a
Library file, an item that shows one). An earlier version refuses them and
changes nothing; without a turn or crop everything is written as before.

## Dropping files on the window (0.41)

**On Windows**, pictures and videos dragged from Explorer onto the window:
the runner registers an OLE drop target on the app window
(`windows/runner/file_drop_target.cpp`, part of Windows: no plugin and
nothing new in the installer) and tells the app on its window channel:
`dragEntered` with the paths, `dragExited`, `filesDropped` (the same call
the program-file drop used). Where OLE cannot be set up the window takes
plain dropped files as before (no highlight). Android has no window to
drop on: nothing changes there.

The app hands them to the page in front (`WindowDrops`): the Slides page,
or an open picture editor over it; with none, the program-file drop as
before (pictures dropped on another page are told to go to the Slides
page). `DevicePort.setFileDragHandler` and `slideMediaAt` are the port
(a fake in tests); `slideMediaAt` reads a dropped file exactly as the file
window's picked one is read (Windows: the same code).

- **While files are over the window** the page is washed over, outlined
  in the accent colour (amber when nothing can be taken), with a card:
  "Drop to add 2 pictures and 1 video to the Library · 1 file is not a
  picture or a video and will be left out", or "Only pictures and videos
  can be added here", or "Controls are locked".
- **One picture or video** opens its editor exactly as + Picture does
  after the file window (the same checks, heavy-file notes and refusals;
  nothing is added until Save).
- **Several** are each checked and kept the same way and added at once,
  named after their files, while a small window counts them; then one
  message: "Added 3 pictures to the Library. 2 were not added: Notes.docx
  is not a picture or a video; Panorama.jpg: Choose a picture no larger
  than 30 MB." with a heavy file named ("Hall is a heavy file (2.4 MB):
  open it to make it lighter.", "Sunrise may stutter on this computer:
  open it to keep it or remove it."). A heavy video dropped with others is
  added marked heavy (its row says "may stutter here") rather than asked
  about one by one. What was added is chosen, on the Pictures tab.
- **On a picture editor**, the first picture or video replaces its file as
  Change picture… does (Fit or Fill and the sides kept, the crop started
  again); any others are named as not used.

Not checked on this computer: the drop itself needs Windows (an app run
as administrator does not get drops from Explorer, as before).

## The bottom band (0.41)

The words of songs and Bible passages in a band across the bottom, for a
church that shows the preacher or a camera picture above them. Code:
`lib/domain/lyric_band.dart` (shape, cut, reference lines),
`lib/domain/scripture_flow.dart` (the budget), `LyricsLook` in
`lib/domain/lyrics.dart`, `LyricStage._band` in `lib/lyrics/lyric_stage.dart`,
`lyBand` in `lib/web_stage/web_page.dart`. Mockup: the Bottom band tab of
the approved Pictures, videos and notices mockup.

### Data

`LyricsLook` has `place` (`full`, the default, or `band`), `bandHeight`
(`third` or `quarter`), `bandLines` (2 or 3, default 3), `bandOpacity` (0 to
100 in steps of 5, default 75) and `bandOnGreen` (default off). `place` is
written only as `band`; each of the others only when it is not the default,
and a missing or odd value reads as the default, so a look that never used
the band is saved and backed up exactly as before. `look.band` is the shape
with a quarter band forced to 2 lines (`BandShape.of`): 3 lines in a quarter
band would be 2.7% of the screen's width, under the smallest size
(`bandSmallest`, 3.2%).

### The cut

Slides are cut once by the host, so every screen shows the same words on the
same slide. Every cut is made under a **mode**: Verses per slide with the
band's shape after it when the band is on (`fill@third3`, `2@quarter2`;
`LyricsLook.cutMode`, `cutModeOf`). Every place that counts or lists slides
(`LyricsController.slidesOf`, `passageOf`, the Library rows, the plan, the
slide editor) uses `cutMode`; Verses per slide chips and their label still
use `versesPerSlide`.

- **The size is fixed**: a share of the screen's "16:9 width"
  (`u = min(width, height × 16 / 9)`, so a phone and a 4:3 projector use the
  same shares), `fraction × 9/16 × .72 / (lines × 1.25)` of `u` (a third and
  3 lines 3.6%, a third and 2 lines 5.4%, a quarter and 2 lines 4.05%): the
  lines take 72% of the band's height at 16:9. Nothing is measured while the
  service runs, and the words never get smaller. The words column is 73% of
  `u`; the reference column 19%.
- **The budget** is lines of letters: `lines` and `charsPerLine =
  floor(.73 / (fontSize × .52))` (40, 27 and 36), counted by wrapping word by
  word (`budgetLines(text, chars)`) with the same `FitBudget` type Fill the
  screen uses (7 lines of 38). `.52` em a letter is a little more than the
  King James text averages in Roboto. `test/lyrics/bottom_band_fit_test.dart`
  measures a quarter of the Bible's chapters with the real font in the
  band's room, for each shape, with Fill and Two: every slide fits.
- **Bible passages** (`cutVerses`): Fill takes whole verses while they fit
  the band; **One, Two and Three** also mean "at most that many" in the band
  (they never exceed what fits), and a verse that does not fit alone is
  split at its punctuation (`splitLongVerse(text, budget)`, up to 16 parts),
  with Two and Three as well. The slide says "verse 16 · 1 of 2" and its
  label "John 3:16 (1)". A verse past the passage (Next at its end) is cut
  to the same budget.
- **Songs and pasted words** (`bandSlides`, `bandSplit`): a slide whose
  lines, counting a long line as the lines it wraps to, are more than the
  band holds is cut into the fewest parts that fit, between typed lines,
  with the most even split; a typed line longer than the band is cut at its
  punctuation first. Parts are labelled "Chorus (1)", "Chorus (2)". A slide
  that fits is untouched.
- **Not cut**: announcements, sermon and announcement layouts, pictures. In
  a sermon only a **Bible passage** slide goes in the band (it is cut by
  the same passage rules); every other layout stays full screen, which
  means the screen moves between the band and the full layout as the
  sermon's slides go by.
- **Changing the band while something shows** (`LyricsController.setLook`):
  a passage keeps its verse as always (the anchor); a song keeps the part it
  is in (by name and how many parts of that name came before); a verse past
  a passage goes back to the passage's slide.

### On the screens

The slide's `lyrics` field gets an optional **`band`** for verse words only
(kind `song` or `scripture`, no picture): `{h, lines, op, ref, sub, green?}`
(`LyricsController.bandField`). `ref` and `sub` are the two lines at the
band's left (`bandReference`). The text is the cut slide's own `text`, as
it always was. A screen that does not know `band` (an older paired phone or
web page) ignores it and draws the same words full screen, as before. Web
screens are sent it checked (`webBand`) and the page draws the same band
(`#lyrBand`). `LyricStage` draws it: the background and Dim as ever, then a
panel (black at the opacity; none at 0) and the words at the fixed size;
a `FittedBox` guards against overflow and is never needed when the cut is
right. Slides cross-fade; nothing else moves, there is no per-frame work.

- **Plain green** (`bandOnGreen`, for a video mixer): only to **this
  computer's second screen** (`LyricTarget.second`, which also feeds its
  copy on Live, host full screen and the simulator; `keysBand`), as
  `band.green`. It draws the broadcast key green `#00B140`, no background,
  no Dim, no panel (a translucent dark panel over green cannot be keyed), the
  words with the shadow, no countdown chip. **Black is plain green too**
  (`blackGreen`), so the mixer shows the camera alone. Phones, tablets and
  web screens keep the background. Cues and notices are drawn over the green
  as for any slide, so the Look says to turn them off for the group on that
  screen. Standby screens (Clear, Panic) are full screen as always.
- **Stacking.** From the bottom edge up: a cue band at the bottom, the
  scrolling notice, then the verse band. `StageBannerFrame` already tells its
  builder how much the cue and notice take at the bottom; a band slide is
  not padded but drawn with `LyricStage.bandLift` of that height, so the
  background still fills the screen and the band keeps its height and is
  never covered. A cue along the top leaves the bottom to the band. The web
  page puts the band `20vh` up over a bottom cue, above the notice, which
  the layer already ends above.
- **Old paired phones** show the words full screen (same slides, fewer
  words each). The confidence monitor (Slides and timer) shows the cut
  words beside the countdown as before.

### Older versions of the app

Saved state is **version 26** and a backup **schema 21** only while
`place` is `band` (`LyricsLook.usesBand`), the next steps after the video slides' 25 and 20 (which come before it on main;
the notices' were 24 and 19). A backup then carries `lyrics` (the look) even with an empty
library, so a restore does not put the words back across the screen. An
earlier version refuses them and changes nothing, as for 24 and 19. Library
files carry no look and are unchanged. Without the band everything is
written as before; the band's other choices are kept in the look, without
marking anything, while the band is off.

### Not in this

A slider for the band's height (two choices), taking a camera in, and
per-screen choices of Full screen or Band.

## The pre-service loop (0.41)

For the half hour before the service, the screens cycle through
announcements, pictures and videos of the Library with the time to the
start in view, start by themselves, and leave the moment Start is pressed
on Live. Approved mockup: "Before the service: a loop that runs by
itself", with every recommendation in it. Code: `lib/domain/preservice_loop.dart`
(plain Dart: what is saved, the order the screens play, when it runs),
`lib/app/lyrics_loop.dart` (`PreServiceLoopController`, a part of the
lyrics controller: where the screens are, what each screen is sent),
`lib/lyrics/loop_parts.dart` (the loop's list and choices, the pane's
bar), `lib/lyrics/loop_stage.dart` (the countdown slide).

### It is the Standby before the service

The Standby section has two lines: **Before the service** (**Same as
during**, or **A loop**) and **During the service** (the Standby choices
as before; with A loop they fold to one line with **Change**). The loop
shows only while nothing is put up (`LyricsController.nothingUp`: no
slide, not Black, no Panic screen), whether or not Clear was pressed:
before the service nothing has usually been put up yet. So a slide sent
takes over, Black and Panic behave as ever, and Clear (or Go back to a
cleared state) brings the loop back **at the step it was on**, counted
afresh. Next and Previous step the loop by hand while it shows (in its
last minutes they do nothing); a mark under the preview goes to that
step. When it stops (Stop, the service starts, nothing left in it) with
nothing up, the screens go on to the Standby of the service (`_standby`
is set, so the During choice shows).

### What it plays (`loopSteps`)

The items in their order: an announcement plays every slide (each slide
whole: points shown one at a time are shown together), each for the
item's seconds (3 to 120, 8 to begin with); a picture shows for its
seconds; a video plays to its end with no sound where it plays (below),
otherwise its first frame shows for its seconds. With a start time set, a
**countdown slide** (8 s) follows every N items (3; 1 to 9) and ends each
round. With no start time there is nothing to count down to: no
countdown slides and no corner. Items deleted from the Library (or that
are no longer an announcement or a picture) are passed over; the
builder names them once ("“Carol service” was deleted from the Library,
so the loop leaves it out") with **OK**, which takes them out of the
list. Kept by id, an Undo of the delete brings them back. A loop with
nothing it can play does not run, and the screens show the Standby of the
service.

### When it runs (`loopRuns`)

Only before the service (no service running or ended) with A loop set.
**By itself** (the default) from N minutes (30; 5 to 60) before the start
time set on Live, or **Only when I press Start the loop**. With no start
time it waits for the press. **Start the loop** on the pane runs it at
any time (and clears a slide that is up, so it is seen); **Stop** ends it
and it does not start by itself again for that start time (a different
start time does). The press is kept on this device only
(`AppState.loopRun`, like `dismissedHints`: not in backups), so a
restart before the service resumes as it was; a press more than 12 hours
old, or a start time more than 3 hours past, is not held. The loop ends
**the moment the service starts**: `AppController.commit` forgets the
press in the save that makes the session active, and the loop follows the
saved state at once (`check()`, run after every save and on the host's
tick). Nothing in the Start flow was changed. **The app never starts a
service by itself**: past the start time the countdown says **Starting
soon** until Start is pressed.

The last M minutes (2; 1 to 10, can be turned off) show only the
countdown slide; past the start time with them off, the items go on with
Starting soon in the corner.

### One clock

The host counts, once a second, on the clock that moves an announcement
on by itself (`LyricsController._autoTimer`, now `_counting`): the two
never run at once, as the loop shows only with nothing up. Every change of
step (by itself or by hand) counts from the start again. The phases
(start by itself, last minutes, Starting soon) follow the wall clock
against the start time, checked a few times a second by the host's tick,
so a clock set back or forward simply moves the loop to where it should
be; nothing is counted from the wall clock between steps. Where in the
round it is, is memory only: a restart starts the round again. Every
screen is sent the step the host is on, so a screen that joins mid-loop
shows it at once.

### What each screen gets

Each step is a `lyrics` field built by `LyricsController.slideField`,
the one path a slide put up takes (background, Dim, size, across, motion,
shadow), with key `loop:<item>:<slide>`. Its look comes from the one
resolver, `LyricsLook.forSlide(item, slide)`, as for a slide put up: the
loop's announcements, pictures and videos take the Songs look, and the
countdown slide, which has no item, `forSlide(null)`, the Songs look as
Standby. A turned or cropped picture goes to paired and web screens as the
copy of the part that shows, as when it is put up. While the loop shows,
the pane's look tag (`lookOnScreens`) names the look of its slide (Songs
for the countdown slide; none for a picture or a video). Each step gets:

| | Gets |
|---|---|
| A slide of an item | the slide as when it is put up; `chip`: "Starts in 17:59" or "Starting soon" (the corner, unless turned off) |
| The countdown slide | `kind: announcement`, `title` "The service starts in", `text` the time ("17:59"), `detail` the church's name, and `count: {v, time, church}` |
| Starting soon | `title` absent, `text` "Starting soon", `detail` the name, `count: {v, church}` (no `time`) |
| A video that plays | `vid` (played once, no sound) only to this computer's second screen and host full screen with no second screen, as a video slide; every other screen, the previews and the Next box draw its first frame |

This version draws `count` as `LoopCountWords`: the line in capitals, the
time large in places of one width (`ClockText`), the name under it, over
the slide's background; it is one picture as the time counts and changes
only to Starting soon. The web page draws it the same in its script
(`webLyrics` passes `count` checked, and the corner's "Starts in …" and
"Starting soon"). **An older paired screen or web page** does not know
`count` and draws the countdown slide as an announcement: "The service
starts in" as the title, the time as the words and the church's name as
the small line, refreshed each second (an older paired screen cross-fades
the time each second); Starting soon is the words "Starting soon" over
the name. It draws the corner's text as its countdown chip ("Starts in
17:59"), and the items as the announcements and pictures they are. A
group showing Slides and timer keeps its countdown (no `confidence`
field, as with nothing up). A group left out with **Shows on** gets what
it would without the loop. The LED sign is not touched: it shows its own
pre-service clock, countdown and STARTING SOON as before.

### Videos in the loop

Behind **Play videos in the loop (try this on your PC first)**, off to
begin with, because the owner has not yet seen a video play well on the
church's PC. Off, a video's row says "Video · its first frame, still" and
it shows for its seconds; on, "Video · 0:24, no sound" with **To its
end**, and its step lasts the video's length (a video whose file is not on
this device shows its first frame for its seconds, "file not here"). The
video is `VideoRun` as for a video slide (`_playing` names the loop's
step), so one player, on the real screen only.

### The pane

STANDBY pill, the preview in a gold frame, gold marks for the round's
steps, "Standby · Loop · Youth camp · slide 1 of 3" with "2 of 10", the
Next box ("Youth camp · slide 2 of 3", "By itself in 7 s" or "When the
video ends, in 12 s"; in the last minutes "Countdown until 10:30" or
"Starting soon, until Start", "Press Start on Live to end the loop"), and
the **PRE-SERVICE LOOP** bar under Clear, Black, Panic and Go back while
the screens are before the service and set to A loop: "Running · ends
when the service starts" with **Stop**, or "Not running · starts at
10:00" with **Start the loop**. After Start on Live it says "The loop
ended at 10:31, when the service started…" until a slide is put up. The
Standby cell says "Loop until 10:30".

### Saved, backups and older versions

`PreServiceLoop` is saved with the library (`lyrics.loop`, each setting
only when not the default, so a loop never set up is not saved) and
carried by backups. Saved state is **version 29** and a backup **schema
24** only while Before the service is A loop (`LyricsLibrary.usesLoop`);
an earlier version refuses them and changes nothing. 27 and 28 (state)
and 22 and 23 (backup) are the numbers of features built beside the loop
and are read too. Set back to Same as during, nothing is marked and the
list is kept.

### Not in this

Playback of a video in the loop needs Windows or Android and is not
checked here (as for video slides). Where in the round the loop is does
not survive a restart (it starts its round again).
## A look for songs and another for Bible passages (0.41)

From the approved mockup (the owner accepted every recommendation in it:
one switch and two tabs, no third tab, the first switch-on copies the look,
the tag and the cells, the shadow per kind and motion shared). Code:
`KindLook` and `LyricsLook` in `lib/domain/lyrics.dart`, `LyricsController`
(what the screens are sent, `lookOnScreens`), the Look and Background
sections in `lyrics_page.dart`, `LookKindTabs`, `LookKindNote` and `LookTag`
in `screens_now_parts.dart`, `lyricLookSummary` in `slides_parts.dart`.

### Data

The look is split in two parts. **`KindLook`** is what can differ between
songs and Bible passages: `background`, `dim`, `size`, `align`, `shadow`,
`place`, `bandHeight`, `bandLines`, `bandOpacity` and `versesPerSlide`.
**`LyricsLook`** holds `songs` (a `KindLook`: the one look while the switch
is off), `bible` (a `KindLook` or null), `perKind` (the switch) and what is
shared: `motion`, `chip`, `bandOnGreen`, `standby`, `panic`, Send to and the
Standby picture or video.

| Setting | With the switch on | Why (the help line) |
|---|---|---|
| Background | one for each | Songs on a photo, readings on a calm design. |
| Where the words sit, with the band's height, lines and opacity | one for each | A reading in a bottom band for the livestream while songs fill the screen. |
| Dim | one for each | Goes with the background. |
| Text size | one for each | Readings are longer than a verse of a hymn. |
| Align | one for each | Long sentences read better from the left. Hymns look right centred. |
| Drop shadow | one for each | Goes with the background: needed on a bright photo, not on a dark design. |
| Verses per slide | Bible tab only | Only Bible passages have verses. With the switch off it stays where it was. |
| Motion | shared | One setting keeps an older computer light; a background that started and stopped moving between items would look like a fault. |
| Countdown in the corner | shared | It belongs to the service, not to a song or a reading. |
| Behind the band (plain green) | shared | It is how the video mixer is wired. |
| Screens, Standby, Panic | shared | Not about one kind of item. Standby and Panic use the Songs look. |

The Songs look's fields are saved at the top level of `look`, where the one
look always was, so a look that never used the switch is written byte for
byte as before and an earlier version reads it. The Bible look is saved
under `bible` (each field left out at its default as the top level's are),
and `perKind: true` only while the switch is on. `songs.versesPerSlide` is
kept but not shown while the switch is on (Verses per slide is on the Bible
tab).

- **Turned on the first time** (`withPerKind(true)` with no `bible`): the
  Bible look is a copy of the look there is, so nothing on any screen
  changes. **Turned off**: `bible` is kept, unused, and comes back when the
  switch is turned on again. With the switch off every change goes to the
  one look (`withKind` writes `songs`).
- A missing or odd `bible` field reads as the default `KindLook`; `perKind`
  with no `bible` (written by hand) reads as a copy of the Songs look;
  anything but `true` is off. Saved state and backups from before it load
  with the switch off and their one look, unchanged.

### One resolver

Nothing draws or cuts with `songs` or `bible` directly. Two functions decide:

- **`LyricsLook.forSlide(item, slide)`**, the look a slide is drawn with
  (`kindOf`): an item of kind `scripture` (looked up, pasted, saved, sent
  from search or the plan) or a slide whose `kind` is `scripture` (a Bible
  passage slide of a sermon or an announcement) takes the Bible look;
  everything else with words takes the Songs look: songs, announcements,
  sermon and announcement layouts (their own background and across, from
  the slide editor, still win, as `LyricSlide.bg` and `align` always did),
  and with no item at all Standby, Panic and Black. With the switch off both
  are the one look. A slide editor slide asks `kindOfDeckSlide` (a Bible
  passage layout is the Bible look).
- **`LyricsLook.cutModeFor(item)`**, the key an item's slides are cut under:
  a Bible passage, and an item made in the slide editor (whose only slides a
  mode cuts are its Bible passage slides), take the Bible look's
  `cutMode`; everything else the Songs look's. So a change to the Bible
  look (Verses per slide, its band) never cuts a song again, and the
  Songs look's band never cuts a passage. `LyricsController.setLook` keeps
  the place of what is showing only when that item's own mode changed.

Every consumer goes through them: `LyricsController.slidesOf` and
`passageOf` (and so the cards, the marks, the status line, Go back, the
plan's Next, moving on by itself), `field` (every screen: this computer's
second screen, its copy on Live, host full screen, the simulator, paired
phones and web screens), `bandField`, `nextField` (the Next box),
`standbyField` (Standby and Panic: the Songs look), the Library rows, the
plan's rows, the template editor's choices, earlier versions, the song
editor's preview, and the slide editor's strip, preview, look rows and
"As on the Slides page" background. Under Black the look is that of the
slide Black hides, so Black is plain green only where that slide's look
puts it in the band over green.

### On the screens, and older screens

**No new field.** Each `lyrics` and `standby` field carries `bg`, `dim`,
`size`, `align`, `shadow` and `band` already worked out for the slide it
holds, so a screen never needs to know which kind it is. **A paired phone
or web page of an older version** draws a song in the Songs look and a
passage in the Bible look exactly as this version does: the background,
Dim, size, Align and shadow are the ones it is sent with each slide, and
the band is drawn where it knows the band (0.41 with the band) or the same
cut words full screen where it does not (as for the band alone). A version
from before the shadow draws its old single shadow, as before. Nothing it
shows is wrong; it only cannot change the look itself.

**Changing background between a song and a passage** reuses the caching
there is: drawn designs paint once into their own layer; photos and Your
picture are Flutter image-cache entries, decoded once. `LyricBackground` now
keeps the last background up while the next one's picture is read (a
picture in the cache answers at once, so nothing is held then), instead of
a dark frame between them; no frame decodes or draws anything new. The web
page keeps the last four backgrounds it made (a canvas or a fetched image
for each background and size) and puts a new picture up once it has loaded,
the last one staying until then.

**Your picture** is one file on this device. Picking it for one tab names
it on that look, and a look of the other kind that showed Your picture is
given the new name too, so every screen fetches the new one. Web screens are
served it while any look in use names it. A backup puts Midnight in place of
it in both looks, as before.

### The pane

- **The switch** is the first line of the Look section, with "One look for
  everything on the screens." under it (the mockup's "as today" is left out:
  it reads oddly once the switch has been there a while). Turning it on
  opens the tab of what is showing.
- **Tabs** (`LookKindTabs`): Songs and Bible passages, in Look and in
  Background, only with the switch on; under them a note of who uses that
  look (`LookKindNote`). A red dot (the LIVE colour, and "on the screens
  now" to a screen reader) marks the tab of what is on the screens. Look and
  Background **open on that tab**, and the tab follows when another kind is
  sent; the operator can choose the other tab at any time. Which tab is
  shown is not saved. A name that does not fit goes on two lines.
- **Look with the switch on**: the tab's Where the words sit (with the
  band's controls), Dim, Text size, Verses per slide (Bible tab only), Align
  and Drop shadow, each with its help line; then, under a dashed line, **Same
  for songs and Bible passages**: Motion, Countdown in the corner and, while
  a look uses the band, Behind the band. With the switch off the section is
  exactly as before plus the switch's line.
- **Background with the switch on**: the tabs and the note, the help line,
  then the picker as before for that tab's look. Your picture's tile is
  shown on either tab while a look uses it. With the switch off there is no
  new line (the mockup's "Turn on … in Look" line is left out, so the
  section is unchanged for a church that does not use the switch).
- **The tag** (`LookTag`) on the status line, only with the switch on:
  gold **Songs look** or **Bible look** for what is on the screens (a slide,
  or a standby screen with words, which is the Songs look); a tap opens Look
  on that tab. A picture or a video shows a quiet **No look**, which does
  nothing (the mockup drew it gold; quiet says it is not a look you can
  open). Black, the countdown, the clock and nothing up show no tag.
- **The cells**: with the switch on, Background says "Songs: Mountain dusk"
  or "Bible: Midnight" and Look "Songs: Dim 40% · …" or "Bible: Bottom band
  · …", for what is on the screens (the Songs look when that has no look).
  The Look summary leaves Verses per slide out of the Songs look's.
- Not done from the mockup: the "· Songs look" / "· Bible look" words on
  the rows of Today's plan (that part of the page is being changed
  elsewhere), and a line in the Standby section (it says so in the Songs
  tab's note instead).

### Saved looks and scenes

**Saved looks** (Appearance, backup schema 11) are the app's own look:
layout, theme, finish and density. **Scenes** are what each group of
screens shows. Neither holds a slide look, so neither changes: a saved look
or a scene never turns the switch on or off or changes a slide look, and
every saved look and scene saved before loads as it did.

### Older versions of the app

Saved state is **version 28** and a backup **schema 23** only while the
switch is on (`LyricsLook.usesPerKind`); a backup then carries `lyrics`
even with an empty library, so a restore does not lose the Bible look. This
version also reads **27** and **22** (another feature's numbers, built
alongside); the accepted numbers are `readableStateVersions` and
`backupSchemaVersions`, and the tests refuse one past the newest of them.
An earlier version refuses state or a backup marked 28 or 23 and changes
nothing. With the switch off nothing is marked: the Bible look kept under
`bible` is ignored by an earlier version, which loses it if it saves the
state again (the switch was off, so nothing on the screens changes).
Library files carry no look and are unchanged.
## Importing songs

One way in for every kind of file, checked before anything is added. Code:
`lib/domain/song_import*.dart` (plain Dart: the readers, the detector and
the check), `lib/lyrics/song_import_page.dart` (the three steps),
`LibraryActions.openImport` in `lib/lyrics/library_list.dart`, and
`DevicePort.pickSongFiles`. Mockup: the approved Song import mockup.

### Where it starts

The Library's menu has **Import songs and files…**, **Paste several
songs…** and **Export the library…** (the old **Import a library file…** is
the first of these). The song editor keeps **Open a text file** for one
song. The page has the steps **Choose**, **Check** and **Done**.

### Choosing

`DevicePort.pickSongFiles` gives a list of `PickedFile` (name and bytes, at
most 16 MiB and one more, so a file that is too big is known to be). On a PC
it is the Open window with several files (`FileDialogs.openMany`, the song
endings first and every file under All files); on Android the document
picker with `EXTRA_ALLOW_MULTIPLE` (request 51, modelled on `pickText`). The
files are read one at a time with a frame between them. Nothing is fetched
from the internet.

### Telling what a file is (`readSongFile`)

By looking inside, never by its ending alone, in this order: the first bytes
(PDF, ZIP with `word/` or `ppt/`, old Office, SQLite, pictures), then the
text (UTF-8 with or without a mark, UTF-16 with a mark or plainly by its
zero bytes, otherwise Windows-1252; a NUL or many control characters is not
text), then the start of the text: `{` and JSON is a Library file (or says
what else it is: a backup, a newer version), `<` is XML (OpenLyrics when it
is a `song` with `properties` or `verse`s, OpenSong when its `lyrics` is
text, ProPresenter 6 and the rest said plainly; malformed XML is "could not
be read, it stops at line N"), `[File]` or `[S A…]` is a SongSelect .usr,
directives in braces (or chords in brackets in a file named .cho, .chordpro,
.chopro, .crd or .pro) is ChordPro, anything else is plain text (SongSelect
text when it ends with the CCLI lines). A file over 2 MB (16 MB for a Library
file, which carries pictures) is refused in plain words, unread. Nothing
throws: a file that cannot be read is an `ImportProblem` with what it is and
the one step that fixes it (Word, PDF, PowerPoint, ProPresenter 6 and 7,
EasyWorship, pictures, archives, Rich Text).

### The formats (what each reader takes, and from where)

- **Plain text** (`song_import_plain.dart`). Songs divided by a line of three
  or more dashes, and after a SongSelect licence line. The first line is the
  title, unless the file opens with a heading or its first line runs straight
  into the words with no blank line, when the file's name is the title (and
  it says so). Sections are `splitSongSections`: blank lines, headings, a
  repeated part plays again. A pasted song's first line is always its title.
  Chords are taken out and counted (`stripPlainChords`): a line of chords above
  the words (every piece a chord symbol, bar line, slash, N.C. or x2, so "Add",
  "Bad", "Egg" and "Am I…" stay), and `[G]`-style chords inside a line (not
  `[Chorus]`). A line of one piece ("A", "Am") goes only when the song has
  other lines of chords and the next line with words on it is not chords.
- **SongSelect lyrics text.** The layout is the one OpenLP's importer
  documents, newer and older: the title, the parts, then a block with the
  writers, `CCLI Song # n`, the copyright (a line with © or Public Domain),
  "For use solely with the SongSelect Terms of Use", and `CCLI License # n`.
  The block is the song's details, never words; the licence number there is
  the sender's, and is not kept.
- **SongSelect .usr** (`song_import_usr.dart`; also .bin). `[S A<number>]`,
  `Title=`, `Author=` (`|` between writers, "Last, First"), `Copyright=`,
  `Fields=` (the parts, divided by `/t`) and `Words=` (the same parts, `/n` a
  new line); a first line in brackets such as "(PRE-CHORUS)" names the part.
- **OpenLyrics** (`song_import_xml.dart`). Root `song` (any namespace; the
  official one is `http://openlyrics.info/namespace/2009/song`), `properties`
  with `titles/title`, `authors/author`, `copyright`, `ccliNo`, `verseOrder`;
  `lyrics/verse[@name]` with `lines`, `<br/>` for a new line (0.8; older
  files have `line` elements). `chord` elements are dropped and counted
  (0.9's wrap words: the words are kept), `comment` is not words. v1 is Verse
  1, c Chorus, b Bridge, p Pre-chorus, e Ending, i Intro, o Other; v1a and
  v1b are one section; a verse repeated in another language is left out.
- **ChordPro** (`song_import_chordpro.dart`). `{title}`/`{t}`, `{artist}`,
  `{composer}`, `{lyricist}`, `{copyright}`, `{ccli}`, `{meta: …}`,
  `{start_of_verse|chorus|bridge}` and `{sov|soc|sob}` with their ends,
  `{comment}`/`{c}` as a section mark (alone, it plays that part again),
  `{start_of_tab}` skipped, `{new_song}` a second song, `#` comments;
  chords in `[brackets]` are taken out and counted. `{ccli}` is not in the
  ChordPro directive list (it is read as a custom directive, as OpenLP's and
  OnSong's readers do), and `{meta: ccli …}` is read too.
- **OpenSong** (`song_import_xml.dart`). Root `song` with `title`, `author`,
  `copyright`, `ccli`, `presentation` (the order, "V1 C V2 C") and `lyrics`
  text: a line beginning with a space is words, `[V1]`, `[C]`, `[B]`, `[P]`,
  `[T]` mark parts, `.` begins a line of chords (counted, dropped), `;` a
  comment, `|` a line break inside a line, `||` a new slide, `_` is drawn out
  and removed, and a digit at the start of a line puts it in that verse.
- **This app's Library file.** `readLibraryFile` as before, now through the
  same check; its service templates and pictures come with its items.

### The check (`SongImportPlan`)

Each song is an `ImportEntry`: the item as it would be saved, notes (a tick
for what was done, plain for what to know), and the song in the Library with
the same title (the same id, for a Library file). Same words (the letters of
each distinct slide, so capitals, punctuation, section names and repeats do
not matter) choose **Skip**; different words choose **Keep both**. Unticking
a song here already skips it; ticking it again keeps both. **Replace** keeps
the song's id (Today's plan finds it), takes the file's words and details, and
unites the tags; the old words are kept as an earlier version by
`LyricsController.changeLibrary`. Every song added or replaced is given the
tag (**imported**; empty for none; a word or two, at most 24 letters), up to
12 tags. The same song twice among the files is added once; the other is a row under
**Left out** ("The same song is in this import twice: only one is added", with
its file name), counted in the summary and on Done. A song too
long for the Library, or a file over a limit, is a problem row, not a crash.
Adding is one `changeLibrary` with one `LibraryUndo`, so Undo, Ctrl+Z and the
Library's Undo button all take the whole import back; the Library is
checked against its 2,000 items before Add is allowed.

### Two fields on a song

`LyricItem.ccli` (digits, at most 12) and `copyright` (one line, at most 200
characters), both optional, left out of the saved item while empty, kept in
the song editor beside Written by, searched, and carried by Library files
and backups. The church's own licence number and the switch are in
`AppState` (`ccliLicence`, `showCopyright`), set in Settings › Church
profile, left out while at their defaults.

### The copyright line on the screens

With the switch on, the first slide of a song (not a later slide, a verse
past a passage, Black or a song with none of its own details) has a
`credit` in the picture's `lyrics` field: writers, copyright, `CCLI Song #
…`, `CCLI Licence # …` (the licence only beside a song's own details),
joined with " · "; a longer one has its copyright, then its writers, shortened
with "…" so the numbers stay whole (`copyrightLine`). Every screen draws it
the same way: type 1.6% of the 16:9 width and never under 11 pixels (on a
screen 320 pixels or more wide), at most two lines (three under 600 pixels),
along the bottom, centred as the slide is, with a margin of 1.2% of that
width. `LyricStage` draws it for the second screen, paired phones and
tablets, full screen, the panel's preview and the simulator; `lyrCredit` on
the web page does the same. Clear of everything else: the words keep clear of
it (their room is shorter by what it needs beyond the margin they leave
anyway), it sits above the scrolling notice and a cue at the bottom (those
shrink the stage as they do for every slide), and above the bottom band
(`bandLift` plus the band's height). It is not drawn over plain green, which
a mixer keys away. A paired phone or web page of an older version ignores the
field and shows the slide as before.

### Older versions of the app

Saved state is **version 30**, a backup **schema 25** and a Library file
**version 8** only while a song has a CCLI number or a copyright, the church
has a licence number or the switch is on; otherwise everything is written as
before. 27 to 29 (state), 22 to 24 (backup) and 6 and 7 (Library file) are
the numbers built beside it on other branches and are read as well. An
earlier version refuses a newer one and changes nothing; this one refuses
31, 26 and 9. A restore of a backup that has the licence number or the switch
brings them back; one from before them leaves this device's as they are.

### Not in this

ProPresenter 7 (a closed binary format), EasyWorship's database, Word, PDF
and PowerPoint (said plainly, with the step that works today); keeping chords; fetching anything from SongSelect or
the internet.

## Phase split

Phase 1 (this branch):

1. The operator panel, as in the mockup, on desktop and phone.
2. Add and edit a song (**Save song**), open a .txt file, delete with
   confirmation.
3. Bible verses: the bundled KJV, references, paste your own.
4. Announcements.
5. The slide on every screen, including the web page.
6. Twelve drawn backgrounds, bundled photos, Your picture.
7. Clear lyrics restores each screen; the library survives.

Phase 2 (not this branch):

- Background videos: three bundled loops, **Find more videos** (opens
  known free-video sites in the browser) and adding your own video
  file; Still pauses them. Needs a video player on Windows and Android
  and a way to reach web screens (served from the host like photos).
- Downloading more public-domain Bible translations (e.g. ASV, WEB) as
  files in the `CSTBIBLE` format into the app's data folder; the
  reference box gets a translation choice.
- Your picture on paired stage screens (sent once over the pairing
  connection, cached by name).
- **Songs attached to program segments** (the agreed next step): a
  segment in a program carries an ordered list of library item ids
  (e.g. "Praise & Worship: Amazing Grace, Holy, Holy, Holy"), and when
  that segment starts its items are lined up on the Lyrics page. Phase 1
  is shaped for it: every library item has a stable `id` that never
  changes when it is edited, and the library records hold only what the
  item is. Ordering and selection live apart from them: `lastUsed` (id to
  wall time) orders Stored songs, and what is selected or on the screens
  is in `LyricsController`. A segment's list would be a list of ids kept
  in the program, read against the library (an id no longer in the
  library is skipped). No UI or saved field for it yet.

## The Save button and the Library tabs (0.41)

### The Save button (`lib/shared/editor_save.dart`)

The song, slide (sermon and announcement) and picture or video editors, and
the four pages outside Slides described under "The same Save elsewhere"
below, share one top-bar button, `EditorSaveButton`, one top bar,
`editorAppBar`, and one page wrapper, `EditorSavePage`; none draws its own. The button is a normal-height pill
level with Undo and the menu (a pill in Flat; in a finish it takes that
finish's own button shape, from the filled-button theme). While nothing has
changed it is outlined, cannot be pressed, and a muted "Saved" stands to its
left ("Not saved yet" for a new item with nothing in it); once something has
changed it is the bright button with a gold dot and "Unsaved changes". On a
phone, or below 760 wide or with text scaled past 1.5, the note is only its
dot (labelled "Unsaved changes" for a screen reader) and the button is the
round tick, grey until something changes.

"Something has changed" is not a flag set by typing: each editor keeps the
item as it opened (`_opened`) and compares what it would save now
(`LyricItem.sameAs`, which ignores the id and save time). Typing a title
back, or Undo to the start, makes the button grey again; a click in a box
changes nothing. A new item counts as unsaved as soon as anything is typed,
and from the start when it is valid as it is (a new picture or video, which
begins with its file's name). Nothing is tracked in a sticky flag.

Ctrl+S (Command+S on a Mac) saves from anywhere on the page, a text box
included, and does nothing while the button is grey. Leaving with changes
(Back, the arrow, Android Back) asks "Save the changes to this song?" with
**Keep editing**, **Discard** and **Save**; Save that fails (a title is
missing) stays in the editor with the problem shown. The song editor had no
such question before; the slide and picture editors asked only Keep editing
or Leave. The song editor's second Save at the foot of its form is gone: the
bar is always in view.

### The same Save elsewhere

The program editor (`lib/programs/template_editor.dart`), the automatic
warning editor (`lib/settings/warning_editor.dart`), Church profile
(`lib/settings/church_profile_page.dart`) and the Appearance page
(`AppearancePage` in `lib/settings/settings_views.dart`) use the same three
shared widgets, so the top bar is the same in every finish and on a phone: the
back arrow, the title one line long from the same inset, the page's own
actions (the warning's **⋮** menu with Delete), then Save 16 px from the edge.
Each decides "changed" by comparing with what the page opened with, not by a
flag: the program's name, group, segments and end screen (as JSON; a kept
draft that is reopened is compared with the saved program, so it counts as
unsaved), the warning (as JSON), the church name, logo and banner, and the
theme and appearance settings. A new program counts as unsaved once anything
differs from an empty one; a new warning is unsaved from the start when its
time is free (it is valid as it is).

Saving never closes the page before it worked. The program editor and the
warning editor are given an `onSave` by their caller (the program's commit,
`saveWarningsWithUndo`) that says whether it worked; on failure the page stays,
with the reason shown (under the form, and in a message) and the same Save
works again once the cause is gone. Church profile and Appearance commit
themselves and show the reason above the form. Validation problems (a program
name already used, a warning time another warning has, text that does not fit)
stay in the page the same way.

The leave question says it in the page's own words (`question` and
`discardNote` on `EditorSavePage`; the defaults are the Slides editors', "the
Library and the screens stay as they were"): "Save the changes to this
program?", "...to this warning?", "...to this church profile?", "...to the
appearance?", each with what Discard means for that page.

Discard in the program editor also drops the draft the app was keeping
(`onDiscard` on `EditorSavePage`); the draft is also dropped as soon as the
page equals the saved program again. The program editor shows "draft saved"
beside its running length while there are changes. Appearance previews changes
live; Discard, like Back, puts the app back as it was.

The warning editor became a page (a box on a computer before; the phone had a
full-screen box): two columns from 980 wide, one below, on a panel of the
finish. Its Delete is in the menu beside Save, as in the picture editor.

Left as they were, on purpose: the upcoming segments of a running service (the
program editor's `upcomingOnly` form, a dialog on a computer) keeps its bottom
**Review rundown changes** button, because it opens a second question before
anything is applied; the segment editor, the end screen, text composer, scene
name, look name and quick-message boxes are dialogs with their own Save/Cancel
row; the quick-message preset page keeps its **Save preset** because the same
composer sends messages and has Test; Segment library, Program details and
Service reports are not edit-then-save pages.

### The Library tabs (`lib/lyrics/library_tabs.dart`)

`LibraryTabRow` replaces the Material tab bar so the row can be driven. It
scrolls sideways when the names do not fit. Where a mouse is connected
(`MouseTracker.mouseIsConnected`; a phone has its swipe instead), an end with
tabs out of view has a small round arrow on a fade of the panel's colour
(`finishLook.panel`, so it matches every finish); the chosen tab is scrolled
fully into view, clear of an arrow, when the page opens and when another tab
is chosen (it had been cut off as "ible verses"). The mouse wheel over the
row scrolls it sideways; at an end, or when every tab fits, the wheel goes to
the list under it. **Ctrl+Tab** and **Ctrl+Shift+Tab** move to the next and
previous tab, round the ends, while the search box is empty.

`LibrarySwipe` lets a finger or pen swipe along the list to the next or
previous tab. The mouse never does (it selects and scrolls; the PC has the
arrows, wheel and Ctrl+Tab). The drag must start on the list, under the box,
tabs and tools; vertical drags still scroll, and a row's tap, its menu, a
long press and select mode work as before. The rows follow the finger (only
painting moves, through `SliverShift`; the head stays), then slide off and
the next tab's slide in (easeOutCubic, about 180 and 220 ms); at the first
or last tab they follow a quarter of the finger and spring back. A swipe
needs 30% of the width or a flick over 700 px/s. While searching, the tabs
are away and the swipe is off. With Reduced motion nothing slides: the tab
just changes. Only the tab on screen builds its rows, so a long list stays
lazy. On the PC, inside the app's own page swipe (`TabSwipeDetector`), the
list's swipe is deeper and wins over the list; at the first and last tab
it holds, so the page does not change under the finger.
