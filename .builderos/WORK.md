# WORK

The work list for this checkout: one row per piece of work, in the order it will be done. A row moves todo → doing → to try (with how to try it) → Closed once someone tried it.

## Last session
**Date:** 2026-12-25 · **By:** Claude, for Mario
**Branch:** plan/screendrop-level
**Did:** Mario accepted the project in docs/plans/screendrop-level.md with its three decisions. Stage 0 passed on a synthetic 12 s recording: the video editor in Sources/Studio, without the drawing engine, opened it, played it, transcribed it, cut 4 s and exported the remaining 8 s with sound
**Stopped at:** Metal Toolchain installed and the editor rebuilt with its two shader files: the same export went from 28 s to 2.2 s for 8 s of video. The cut and the export were run by code, not by clicking in the window. The app does not link the module yet
**Next:** merge the stage 0 pull request, then measure idle memory, launch time and time to first capture, then stage 1 (new look)

## Open
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 1 | On-screen text per keyframe in the Report for AI | hand a recording to Claude with the context it needs | to try | Mario | | initiatives/report-keyframe-text, claude/mystifying-goldberg-775d79 | record a bug with text on screen, make the Report for AI, paste it into Claude | 2026-12-12 |
| 2 | Draw on an area capture in place, tools hidden from Settings | Mario draws on every area capture and goes through Edit today | to try | Mario | | initiatives/area-markup, area-markup | in the installed app, capture an area, draw an arrow, press Return and paste; hide a tool in Settings > Screenshots > Drawing tools | 2026-12-18 |
| 4 | Take over what Screendrop does better, keeping what Screenme does better | Mario wants Screendrop's level with our extras on top | doing | Claude | | docs/plans/screendrop-level.md, plan/screendrop-level | | 2026-12-25 |

## Closed
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 3 | Annotate for AI: talk and draw with one shortcut, and the spoken language setting | show an agent what to fix without the recording bar, and get Italian transcribed as Italian | done | Mario | | feat/annotate-while-talking | tried: Mario: voice and a drawing arrived in the report; the name Screenme was heard as Scremmy | 2026-12-22 |
