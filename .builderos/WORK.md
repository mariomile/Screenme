# WORK

The work list for this checkout: one row per piece of work, in the order it will be done. A row moves todo → doing → to try (with how to try it) → Closed once someone tried it.

## Last session
**Date:** 2026-12-22 · **By:** Claude, for Mario
**Branch:** feat/annotate-while-talking
**Did:** built Annotate for AI (⌥⇧S: tap records screen and voice, hold draws with the pointer, tap stops and copies the Report for AI) and the Spoken language setting; unit tests pass; installed in /Applications; spoken language set to it-IT on this Mac, and a synthetic Italian clip that came out garbled before is now transcribed correctly, without punctuation. Parlo stays out, by Mario's choice
**Stopped at:** a scripted live trial of the installed app passed: tap, two drawings by holding, tap, both marks in the report, copied 1.6 s after the stop with nothing said. Not tried: a real voice together with drawing, pins while holding, a second screen, the UI tests. Committed, pull request opened from this branch
**Tried by Mario 2026-12-22:** voice and a drawing together, report pasted into Claude; the name Screenme was heard as Scremmy
**Next:** merged at Mario's word; then write the full project for row 4 (port into Screenme, Screendrop's UX and UI included)

## Open
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 1 | On-screen text per keyframe in the Report for AI | hand a recording to Claude with the context it needs | to try | Mario | | initiatives/report-keyframe-text, claude/mystifying-goldberg-775d79 | record a bug with text on screen, make the Report for AI, paste it into Claude | 2026-12-12 |
| 2 | Draw on an area capture in place, tools hidden from Settings | Mario draws on every area capture and goes through Edit today | to try | Mario | | initiatives/area-markup, area-markup | in the installed app, capture an area, draw an arrow, press Return and paste; hide a tool in Settings > Screenshots > Drawing tools | 2026-12-18 |
| 4 | Take over what Screendrop does better, keeping what Screenme does better | Mario wants Screendrop's level with our extras on top | todo | Mario | the written project, then Mario's acceptance | | | 2026-12-22 |

## Closed
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 3 | Annotate for AI: talk and draw with one shortcut, and the spoken language setting | show an agent what to fix without the recording bar, and get Italian transcribed as Italian | done | Mario | | feat/annotate-while-talking | tap ⌥⇧S and talk, hold ⌥⇧S and circle something, tap ⌥⇧S, wait for "Report for AI copied", paste into Claude Code | 2026-12-22 |
