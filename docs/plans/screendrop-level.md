# Project: Screenme at Screendrop's level

Status: accepted by Mario on 2026-12-25, the three decisions included. Written 2026-12-22.
Screens: [screendrop-level.html](screendrop-level.html), drawings of every surface except Settings and the welcome, which are drawn at the start of stage 1.
Reference: [Screendrop](https://github.com/fayazara/Screendrop) v0.48.0, commit `904dff5`. Its code and documents were read; the app was not run.

## Result

Screenme looks and feels as finished as Screendrop, finds any capture as fast, and edits a recording as well, while staying the capture tool made for working with agents.

Done when Mario can do these five things without opening another app:

1. Find an old capture by what it shows, its app or its category.
2. Mark up a screenshot in an editor he likes looking at.
3. Record a demo with his camera, cut it by its transcript, add captions and export it.
4. Send that demo as a link that opens on a page with the video and its transcript.
5. Hand any capture or recording to an agent, as today.

## What we take, what we keep

| Area | Screendrop | Screenme today | Decision |
|---|---|---|---|
| Look | One set of colors, radii, type and motion; Liquid Glass controls | Older materials, each window styled by itself | Take theirs |
| Library | Sidebar with categories and apps, inspector, similar images | History grid by day, search by text | Take the layout and analysis, on our capture store |
| Cards after a capture | Stack at the screen edge that tucks away, multi-select drag | Quick Access cards | Take the behavior, keep our actions |
| Screenshot editor | Floating tools, look settings in one card, 3D perspective, progressive blur | Toolbar and side panel, notes for AI, drawing in place | Take layout and effects, keep our drawing engine |
| Video editor | Clips, per-clip speed, transcript cuts, captions, camera layouts, overlays, audio lanes, redaction | Trim, background, zoom, cursor, one speed | Take theirs whole |
| Recording | Camera, screen and input kept as separate tracks; teleprompter | One flat video, camera filmed in a bubble | Take the format, keep our recorder and live drawing |
| Share page | Cloudflare Worker with comments and view counts | Public link to the raw file | Build our own page, without a server |
| Agents | MCP that edits and exports recordings | CLI and MCP for capture, reports, redaction, upload, settings | Keep ours, add editing |
| Only ours | | Report for AI, Annotate for AI, drawing while recording, scrolling capture, translation, GIF recording and export, color picker, measure, Before & After | Keep, and give them the best places in the new screens |

## Design

Rules for every surface, taken from Screendrop's design code:

- **Neutral chrome, color from the content.** Text and icons use the system's label colors. The system accent marks selection, switches and the one main action. Red means recording or removing.
- **Glass is for controls only.** Panels, the timeline and lists are plain fills. Glass never sits on glass.
- **One spacing and corner scale.** Spacing 2, 4, 6, 8, 12, 16, 20, 28. Corners 6, 8, 10, 16, 22. A nested corner is the inner radius plus the padding.
- **Short motion.** Controls settle in 0.22 to 0.34 s, panels move in 0.32 s without bounce, timeline edits land at once. Reduce Motion turns the springs off.
- **One main action per window.** Everything else is a quiet button or a menu item.

### Surfaces

| Surface | Layout | What is ours in it |
|---|---|---|
| Library | Sidebar (all, screenshots, recordings, categories, apps), grid or list, inspector on the right. Space previews, Return renames, multi-select drags out | Copy for AI is the main button on a screenshot, Report for AI on a recording. Before & After on two selected captures |
| Quick Access | Cards stacked at the screen edge, newest on top; hover shows the actions; the stack tucks into a handle | Copy for AI and Report for AI on the card |
| Recording bar | One bar that turns from setup (source, camera, microphone, audio, timer) into controls (time, pause, draw, restart, stop) | Drawing and pins. Annotate for AI uses the bar without the setup |
| Screenshot editor | Picture on a plain ground, floating tool row under it, look card at the side | Note for AI on each mark, Redact Sensitive Info. Drawing in place gets the same tool row |
| Video editor | Preview on top, settings on the right, timeline with lanes below, script pane beside the preview | Report for AI beside Export and Share. Drawings and pins shown as marks on the timeline |
| Share page | Video, title, transcript that follows and seeks, search | Marks from the recording as chapters |
| Settings and welcome | Sidebar with search; a welcome that asks for permissions one at a time | Spoken language and the agent connection in the welcome |

**Video editor layout.** Screendrop has two: the one with the settings sidebar, shown in its video and screenshots, and a new one without it, added on 2026-12-22 behind an experimental switch. We take the first: it is the one in public use.

## How we build it

**Port into Screenme, not a fork.** Screendrop is 96,500 lines without a test target and releases almost daily; Screenme is 25,700 with tests. A fork would mean moving everything that is only ours onto code we did not write. We copy the chosen parts once, at the commit above, and own them from then on. No syncing with later versions.

**The video editor is its own module.** Its code lives in `Sources/Studio` as a separate target, with the compiler settings it was written for, and the app talks to it through a small interface: open a recording, export it, share it, make a report. The editor, exporter and recording files are about 40,000 lines, plus 3,700 for the layout we want. Few files outside that set are needed: settings, history, upload and wallpapers, which we replace with ours.

**A recording becomes a folder.** Screen, camera, input events and edits are separate files, so nothing is burned in. Our recorder writes that folder; Screendrop's recorder is not taken.

- History, the command line and Quick Access keep pointing at one item per recording.
- Report for AI and Copy use a rendered video with the cursor drawn in.
- Drawings made while recording stay in the screen track, as today.
- Annotate for AI keeps writing one flat video: it must reach the clipboard in seconds.
- Recordings made before this open in the editor as a screen track alone. Their camera and cursor cannot be separated.

**Requires macOS 26.4** (today 15). The editor and the glass controls are written for it. Anyone on an older version stays on the last build before stage 1.

**The new code gets tests where a break costs work:** opening and saving a project, cuts keeping sound in sync, transcript cuts, export length, the report from a recording folder.

### Licenses

| Part | License | What we do |
|---|---|---|
| Screendrop's own code | CC0: free to copy, no credit required | Copy, and credit it in the README |
| Its drawing engine (`Screendrop/Engine`, 6,900 lines) | Declared a port of tldraw, whose current license forbids production use without an agreement | Do not copy. Ours stays |
| Its share page (`screendrop-worker`) | None declared | Do not copy. Write ours |
| Typing and click sounds | MIT | Copy with the license file |
| Wallpapers and other artwork | Not checked | Copy nothing until its origin is known |

This is a reading of the license files, not legal advice.

## Stages

Each stage ends installed on Mario's Mac, usable, and merged on its own. Sizes are relative.

**The order follows use.** On 2026-12-22 the captures folder held 387 images and 12 videos. What he touches every day comes first; the video editor is the largest piece and comes after it.

| # | Stage | Size | Delivers | Done when |
|---|---|---|---|---|
| 0 | Proof | small | The video editor's code compiling as a module here, opening one hand-made recording folder | It opens, plays and exports. If it needs the drawing engine or most of Screendrop, stop and rethink stages 4 to 6 |
| 1 | New look | medium | Colors, type, spacing, motion and glass controls in one place; Quick Access, recording bar, Settings and welcome moved to them | Every one of those surfaces matches its drawing, in light and dark |
| 2 | Library | medium | Replaces the History window: sidebar, categories, apps, inspector, similar images, list view, rename | A capture is found by text, app or category; all existing captures are there with their edits |
| 3 | Screenshot editor | medium | Floating tool row, look card, perspective, progressive blur, saved looks | Old edits reopen unchanged; drawing in place uses the same row |
| 4 | Recording folder | large | Separate screen, camera and input tracks from our recorder; report, GIF, CLI and upload read from it | Every current recording feature works on the new format, including a crash halfway |
| 5 | Video editor | large | The ported editor replaces ours: clips, speed, zoom, cursor, camera layouts, overlays, audio, redaction, export | A two minute demo with camera is cut and exported; GIF export and Report for AI still work |
| 6 | Script and captions | medium | Transcript pane, cutting by words, fillers and pauses, captions | An Italian recording is cut by its words and exported with captions |
| 7 | Share page | medium | A page uploaded beside the video to his own bucket: player, transcript, chapters, preview image | A link opens on a phone and in Slack shows the preview image |
| 8 | Extras | small each | Teleprompter, Apple Shortcuts and Siri, typing sounds, editing recordings through our MCP | Each is tried by Mario on its own |

Stage 0 runs first because it is cheap and decides whether stages 4 to 6 stand. Stages 1 to 3 do not depend on it.

## Baseline before stage 1

Measured on 2026-12-25 on the installed app, commit `2f7c932`, five restarts, other jobs running on the Mac (load 6 to 12). Each run: launch, 30 s idle, four captures of a 400x300 area through the command line, 30 s idle.

| | Median | Lowest | Highest |
|---|---|---|---|
| Launch, until it answers a command | 221 ms | 209 | 322 |
| Memory after 30 s idle | 47 MB | 17 | 61 |
| First capture | 196 ms | 129 | 240 |
| Next captures | 96 ms | 71 | 126 |
| Memory 30 s after four captures | 51 MB | 43 | 94 |

The runs differ from each other by more than the 10% allowed, so a later build is compared by running both, one after the other, on a quiet Mac. After three days of use the same app held 224 MB, with a peak of 578 MB.

### After stage 1

Measured on 2026-12-26, both builds one after the other with the same steps, load 3 to 4. Medians of five restarts:

| | Before (`2f7c932`) | Stage 1 |
|---|---|---|
| Launch, until it answers a command | 219 ms | 183 ms |
| Memory after 30 s idle | 14 MB | 14 MB |
| First capture | 174 ms | 176 ms |
| Next captures | 127 ms | 131 ms |
| Memory 30 s after four captures | 47 MB | 48 MB |

Within the 10% allowed.

### After stage 2

Measured on 2026-12-27, both builds in turn with the same steps on an empty Library, load 3. Medians of four restarts:

| | Before (`021c687`) | Stage 2 |
|---|---|---|
| Launch, until it answers a command | 459 ms | 482 ms |
| Memory after 30 s idle | 83 MB | 82 MB |
| First capture | 122 ms | 116 ms |
| Next captures | 105 ms | 114 ms |
| Memory 30 s after four captures | 84 MB | 83 MB |

Within the 10% allowed. With 434 captures already read the numbers are the same. Reading them the first time took about five and a half minutes in the background, with a peak of 611 MB.

### After stage 3

Measured on 2026-12-27, both builds in turn on copies of the same data, load 3 to 4. Medians of four restarts, with the lowest and highest:

| | Before (`972f913`) | Stage 3 |
|---|---|---|
| Launch, until it answers a command | 343 ms (335 to 381) | 379 ms (361 to 925) |
| Memory after 30 s idle | 58 MB (39 to 63) | 53 MB (52 to 64) |
| First capture | 145 ms (137 to 160) | 158 ms (144 to 178) |
| Next captures | 94 ms (80 to 125) | 102 ms (87 to 125) |
| Memory 30 s after four captures | 61 MB (42 to 66) | 55 MB (53 to 66) |

Captures are within the 10% allowed. Launch is 36 ms slower, right at the limit and less than one restart differs from the next.

### After stage 4

Measured on 2026-12-27, both builds in turn on copies of the same data. Medians of three restarts, with the lowest and highest:

| | Before (stage 3) | Stage 4 |
|---|---|---|
| Launch, until it answers a command | 330 ms (328 to 360) | 346 ms (329 to 349) |
| Memory after 30 s idle | 49 MB (49 to 49) | 49 MB (49 to 58) |
| First capture | 183 ms (167 to 188) | 176 ms (174 to 183) |
| Next captures | 113 ms (86 to 153) | 103 ms (95 to 134) |
| Memory 30 s after four captures | 52 MB (51 to 52) | 51 MB (51 to 61) |

Within the 10% allowed. While it records, writing the separate tracks costs more: full screen at 60 fps goes from 106 to about 230 MB and from 2.5 to 3.1 s of CPU every 10 s, and gets 51 to 57 frames a second instead of 56 to 58. At 30 fps no frame is lost.

### After stage 5

Measured on 2026-12-27, the same way.

| | Before (stage 4) | Stage 5 |
|---|---|---|
| Launch, until it answers a command | 357 ms (345 to 465) | 368 ms (340 to 374) |
| Memory after 30 s idle | 49 MB (41 to 59) | 49 MB (48 to 58) |
| First capture | 175 ms (154 to 199) | 176 ms (171 to 184) |
| Next captures | 107 ms (91 to 166) | 98 ms (84 to 117) |
| Memory 30 s after four captures | 50 MB (45 to 61) | 52 MB (44 to 60) |

Within the 10% allowed. With an editor open on a two minute recording with a camera, 380 to 515 MB; exporting it at full size and 60 fps takes 27 s.

### After stage 6

Measured on 2026-12-28, the same way.

| | Before (stage 5) | Stage 6 |
|---|---|---|
| Launch, until it answers a command | 347 ms (327 to 490) | 366 ms (365 to 369) |
| Memory after 30 s idle | 49 MB (49 to 58) | 51 MB (49 to 60) |
| First capture | 155 ms (151 to 165) | 161 ms (153 to 191) |
| Next captures | 109 ms (99 to 137) | 107 ms (93 to 136) |
| Memory 30 s after four captures | 53 MB (51 to 60) | 53 MB (51 to 64) |

Within the 10% allowed.

## Left out

- **Comments, likes and view counts on the share page.** They need a server and sign-in. The page is a file in the bucket.
- **Screendrop's newer video editor layout,** for the reason above.
- **Skin smoothing and face light.** Nobody asked for them.
- **Unsplash and downloadable wallpaper packs.** They add an outside service.
- **A Raycast extension.** `screenme://` links already work there.

## Risks

| Risk | What we do |
|---|---|
| Screenme stops being light. The code grows from about 26,000 to about 70,000 lines | Measure idle memory, launch time and time to first capture before stage 1. After each stage, idle memory and time to capture must stay within 10%; the editor loads only when opened |
| We own 40,000 lines we did not write | It sits behind one interface, with tests on the paths above. Bugs are fixed here |
| The new recording format breaks Report for AI, the thing only we have | Stage 4 finishes only when the report tests pass on both formats |
| A recording is lost in a crash | The folder is written as it records, and an unfinished one is recovered at launch |
| Categories need Apple Intelligence | Without it, simple rules decide the category. Search by text and app does not depend on it |

## What changes in PRODUCT.md

"Leggero beats complete" is a stated non-goal argument against parity with CleanShot. This project trades part of it away. Proposed wording: *light in use: instant to capture, quiet when idle. Features may be many as long as those two hold.*
