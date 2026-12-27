# WORK

The work list for this checkout: one row per piece of work, in the order it will be done. A row moves todo → doing → to try (with how to try it) → Closed once someone tried it.

## Last session
**Date:** 2026-12-27 · **By:** Claude, for Mario
**Branch:** recording-folder; stage 5 on video-editor, in .claude/worktrees/video-editor
**Did:** finished stage 4 of row 4, the recording folder: tried with real recordings (GIF, sound, pause, restart, discard, a window, drawing, a crash halfway that came back), ten faults from an independent review fixed, 368 + 28 unit tests pass. Started stage 5: the old video editor is out of the app and the new one connected
**Stopped at:** stage 4 is being measured against the build before it, then it is merged and installed. Stage 5 has never been compiled in the app. The camera track is not tried with a real camera (the Mac's lid was closed). The interface tests still cannot run: macOS times out enabling automation, which only Mario can allow
**Next:** merge and install stage 4; compile and try stage 5; then stages 6 to 8 and the report to Mario

## Open
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 1 | On-screen text per keyframe in the Report for AI | hand a recording to Claude with the context it needs | to try | Mario | | initiatives/report-keyframe-text, claude/mystifying-goldberg-775d79 | record a bug with text on screen, make the Report for AI, paste it into Claude | 2026-12-12 |
| 2 | Draw on an area capture in place, tools hidden from Settings | Mario draws on every area capture and goes through Edit today | to try | Mario | | initiatives/area-markup, area-markup | in the installed app, capture an area, draw an arrow, press Return and paste; hide a tool in Settings > Screenshots > Drawing tools | 2026-12-18 |
| 4 | Take over what Screendrop does better, keeping what Screenme does better | Mario wants Screendrop's level with our extras on top | doing | Claude | | docs/plans/screendrop-level.md, stages 1 to 3 merged, stage 4 on recording-folder, stage 5 on video-editor | Library: open it from the menu bar, search a word you remember from a screenshot, press Space, Return to rename. Editor: open a screenshot, tilt it and blur an edge in the look card, save the look, press Done | 2026-12-27 |
| 5 | Record for agent, like Loom: button in the recording bar, pick an element on screen, thumbnails of what was pointed at, visited links, a prompt split into tasks to review, Send to agent | Mario asked to integrate https://www.loom.com/share/7b38f40233934ed7bd995d043b83b228 | to try | Mario | | main, merged from record-for-agent | in the installed app: ⇧⌘5, pick the screen, For Agent, press the pointer button on the bar, point at things while you talk, stop, check the tasks, Send | 2026-12-26 |

## Closed
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 3 | Annotate for AI: talk and draw with one shortcut, and the spoken language setting | show an agent what to fix without the recording bar, and get Italian transcribed as Italian | done | Mario | | feat/annotate-while-talking | tried: Mario: voice and a drawing arrived in the report; the name Screenme was heard as Scremmy | 2026-12-22 |
