# WORK

The work list for this checkout: one row per piece of work, in the order it will be done. A row moves todo → doing → to try (with how to try it) → Closed once someone tried it.

## Last session
**Date:** 2026-12-27 · **By:** Claude, for Mario
**Branch:** library
**Did:** merged Record for Agent (pull request 6). Built stage 2 of row 4, the Library, in place of the History window; it is installed and its draft pull request 7 is open. Then a strict code quality review restructured its code (commit `2087b6f`, on the `library` branch, not pushed or installed yet): 347 + 28 unit tests pass
**Stopped at:** an independent review of that commit is running. The interface tests did not start: macOS timed out enabling automation, and a macOS window on Mario's Mac waits for an answer. The Record for Agent interface test also waits for Mario's answer about speech recognition
**Next:** fix what the review finds, run the interface tests, install, push to pull request 7. Then Mario tries the Library and merges, and stage 3 of row 4 starts, the screenshot editor

## Open
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 1 | On-screen text per keyframe in the Report for AI | hand a recording to Claude with the context it needs | to try | Mario | | initiatives/report-keyframe-text, claude/mystifying-goldberg-775d79 | record a bug with text on screen, make the Report for AI, paste it into Claude | 2026-12-12 |
| 2 | Draw on an area capture in place, tools hidden from Settings | Mario draws on every area capture and goes through Edit today | to try | Mario | | initiatives/area-markup, area-markup | in the installed app, capture an area, draw an arrow, press Return and paste; hide a tool in Settings > Screenshots > Drawing tools | 2026-12-18 |
| 4 | Take over what Screendrop does better, keeping what Screenme does better | Mario wants Screendrop's level with our extras on top | doing | Claude | | docs/plans/screendrop-level.md, stage 1 merged, stage 2 on library | stage 2, in the installed app: open Library from the menu bar, search a word you remember from a screenshot, press Space, Return to rename, pick an app in the sidebar, select two and choose Before & After | 2026-12-27 |
| 5 | Record for agent, like Loom: button in the recording bar, pick an element on screen, thumbnails of what was pointed at, visited links, a prompt split into tasks to review, Send to agent | Mario asked to integrate https://www.loom.com/share/7b38f40233934ed7bd995d043b83b228 | to try | Mario | | main, merged from record-for-agent | in the installed app: ⇧⌘5, pick the screen, For Agent, press the pointer button on the bar, point at things while you talk, stop, check the tasks, Send | 2026-12-26 |

## Closed
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 3 | Annotate for AI: talk and draw with one shortcut, and the spoken language setting | show an agent what to fix without the recording bar, and get Italian transcribed as Italian | done | Mario | | feat/annotate-while-talking | tried: Mario: voice and a drawing arrived in the report; the name Screenme was heard as Scremmy | 2026-12-22 |
