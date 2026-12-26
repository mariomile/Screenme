# WORK

The work list for this checkout: one row per piece of work, in the order it will be done. A row moves todo → doing → to try (with how to try it) → Closed once someone tried it.

## Last session
**Date:** 2026-12-26 · **By:** Claude, for Mario
**Branch:** new-look
**Did:** Stage 1 of docs/plans/screendrop-level.md (the new look) built, reviewed, installed on Mario's Mac and measured: launch, memory and captures within 10% of before. All 322 unit tests pass (text recognition works again, no restart needed). Interface tests: 18 of 20 pass, 1 skipped, the watermark one fails only while a macOS permission notice covers the area it captures and passes elsewhere on the screen. The GIF test read a still, unfinished file: fixed. A recording from the new bar works
**Stopped at:** pull request 5 is a draft; Mario asked for a strict code quality review and an independent one is running, no findings yet. Loom's Record for Agent video watched and compared with Screenme (row 5)
**Next:** fix what the review finds, merge pull request 5, then row 5, then stage 2, the Library

## Open
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 1 | On-screen text per keyframe in the Report for AI | hand a recording to Claude with the context it needs | to try | Mario | | initiatives/report-keyframe-text, claude/mystifying-goldberg-775d79 | record a bug with text on screen, make the Report for AI, paste it into Claude | 2026-12-12 |
| 2 | Draw on an area capture in place, tools hidden from Settings | Mario draws on every area capture and goes through Edit today | to try | Mario | | initiatives/area-markup, area-markup | in the installed app, capture an area, draw an arrow, press Return and paste; hide a tool in Settings > Screenshots > Drawing tools | 2026-12-18 |
| 4 | Take over what Screendrop does better, keeping what Screenme does better | Mario wants Screendrop's level with our extras on top | doing | Claude | | docs/plans/screendrop-level.md, new-look | stage 1, in the installed app: record from the bar, tuck the Quick Access cards into the edge, search in Settings | 2026-12-26 |
| 5 | Record for agent, like Loom: button in the recording bar, pick an element on screen, thumbnails of what was pointed at, visited links, a prompt split into tasks to review, Send to agent | Mario asked to integrate https://www.loom.com/share/7b38f40233934ed7bd995d043b83b228 | todo | Claude | row 4 stage 1 merged | | | 2026-12-26 |

## Closed
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 3 | Annotate for AI: talk and draw with one shortcut, and the spoken language setting | show an agent what to fix without the recording bar, and get Italian transcribed as Italian | done | Mario | | feat/annotate-while-talking | tried: Mario: voice and a drawing arrived in the report; the name Screenme was heard as Scremmy | 2026-12-22 |
