# WORK

The work list for this checkout: one row per piece of work, in the order it will be done. A row moves todo → doing → to try (with how to try it) → Closed once someone tried it.

## Last session
**Date:** 2026-12-27 · **By:** Claude, for Mario
**Branch:** script-captions; stages 7 and 8 on share-page and extras, each in its own worktree
**Did:** stage 5 merged and installed (2fce8bc). Stage 6, script and captions, tried in the app on the Italian demo: 13 cuts suggested, Cut All takes it from 63.0 to 38.1 s, the exported captions follow the cuts. Found there: a filler cut between two words said without a pause was not struck out in the script; fixed, not tried again yet. Stage 7, the share page, compiles and its unit tests pass
**Stopped at:** waiting for the machine's build queue: the stage 6 tests and build with the fix, an upload of the share page to a local stand-in for the bucket, the first compile of stage 8
**Next:** see the fix in the app, merge and install stage 6; then stage 7, then stage 8 with the typing sounds; then the report to Mario

## Open
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 1 | On-screen text per keyframe in the Report for AI | hand a recording to Claude with the context it needs | to try | Mario | | initiatives/report-keyframe-text, claude/mystifying-goldberg-775d79 | record a bug with text on screen, make the Report for AI, paste it into Claude | 2026-12-12 |
| 2 | Draw on an area capture in place, tools hidden from Settings | Mario draws on every area capture and goes through Edit today | to try | Mario | | initiatives/area-markup, area-markup | in the installed app, capture an area, draw an arrow, press Return and paste; hide a tool in Settings > Screenshots > Drawing tools | 2026-12-18 |
| 4 | Take over what Screendrop does better, keeping what Screenme does better | Mario wants Screendrop's level with our extras on top. Long run: on 2026-12-27 Mario asked to finish every stage without stopping to ask, test it, and report once at the end | doing | Claude | | docs/plans/screendrop-level.md, stages 1 to 5 merged and installed; 6 on script-captions, 7 on share-page, 8 on extras | Library: open it from the menu bar, search a word you remember from a screenshot, press Space, Return to rename. Editor: open a screenshot, tilt it and blur an edge in the look card, save the look, press Done. Video: double click a recording, split it, change speed, open Script, Export | 2026-12-27 |
| 5 | Record for agent, like Loom: button in the recording bar, pick an element on screen, thumbnails of what was pointed at, visited links, a prompt split into tasks to review, Send to agent | Mario asked to integrate https://www.loom.com/share/7b38f40233934ed7bd995d043b83b228 | to try | Mario | | main, merged from record-for-agent | in the installed app: ⇧⌘5, pick the screen, For Agent, press the pointer button on the bar, point at things while you talk, stop, check the tasks, Send | 2026-12-26 |

## Closed
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 3 | Annotate for AI: talk and draw with one shortcut, and the spoken language setting | show an agent what to fix without the recording bar, and get Italian transcribed as Italian | done | Mario | | feat/annotate-while-talking | tried: Mario: voice and a drawing arrived in the report; the name Screenme was heard as Scremmy | 2026-12-22 |
