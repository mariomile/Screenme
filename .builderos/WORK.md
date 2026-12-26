# WORK

The work list for this checkout: one row per piece of work, in the order it will be done. A row moves todo → doing → to try (with how to try it) → Closed once someone tried it.

## Last session
**Date:** 2026-12-26 · **By:** Claude, for Mario
**Branch:** record-for-agent
**Did:** Record for Agent, all six pieces asked from the Loom: the For Agent button in the recording bar, pointing at an element by name, small pictures of what was pointed at, the browser pages that were open, tasks to review split from what was said, and Send to Claude Code, Codex or Cursor. An independent review found 12 problems, all fixed; two reach further: Hide sensitive info when sharing now also covers window titles, page addresses and the transcript in every report, and text being typed never becomes an element's name. Also fixed: the documented link screenme://annotate-for-ai never worked. 336 + 28 unit tests and the 5 recording interface tests pass. Installed on Mario's Mac
**Stopped at:** draft pull request open. Not tried yet: visited pages (macOS waits for Mario's answer on controlling Chrome) and opening each agent with Send
**Next:** Mario tries row 5 and merges, then stage 2 of row 4, the Library

## Open
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 1 | On-screen text per keyframe in the Report for AI | hand a recording to Claude with the context it needs | to try | Mario | | initiatives/report-keyframe-text, claude/mystifying-goldberg-775d79 | record a bug with text on screen, make the Report for AI, paste it into Claude | 2026-12-12 |
| 2 | Draw on an area capture in place, tools hidden from Settings | Mario draws on every area capture and goes through Edit today | to try | Mario | | initiatives/area-markup, area-markup | in the installed app, capture an area, draw an arrow, press Return and paste; hide a tool in Settings > Screenshots > Drawing tools | 2026-12-18 |
| 4 | Take over what Screendrop does better, keeping what Screenme does better | Mario wants Screendrop's level with our extras on top | doing | Claude | | docs/plans/screendrop-level.md, stage 1 merged | stage 1, in the installed app: record from the bar, tuck the Quick Access cards into the edge, search in Settings | 2026-12-26 |
| 5 | Record for agent, like Loom: button in the recording bar, pick an element on screen, thumbnails of what was pointed at, visited links, a prompt split into tasks to review, Send to agent | Mario asked to integrate https://www.loom.com/share/7b38f40233934ed7bd995d043b83b228 | to try | Mario | | record-for-agent | in the installed app: ⇧⌘5, pick the screen, For Agent, press the pointer button on the bar, point at things while you talk, stop, check the tasks, Send | 2026-12-26 |

## Closed
| # | What | Why | Status | Who | Waits on | Where | Try | Updated |
|---|---|---|---|---|---|---|---|---|
| 3 | Annotate for AI: talk and draw with one shortcut, and the spoken language setting | show an agent what to fix without the recording bar, and get Italian transcribed as Italian | done | Mario | | feat/annotate-while-talking | tried: Mario: voice and a drawing arrived in the report; the name Screenme was heard as Scremmy | 2026-12-22 |
