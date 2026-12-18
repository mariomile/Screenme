# Roadmap: Screenme

**Verified:** 2026-10-22 @ eb39dd1

## Direction
A personal, native macOS capture tool for Mario, open source, grown in layers and now built through all of them: capture and Quick Access, annotation and OCR, recording, scrolling capture, backgrounds, the video editor, Report for AI, the command line tool and MCP server, and upload to his own bucket. It is in daily use `[doc:user-2026-10-22-in-daily-use]`. The one initiative below went through the BuilderOS gates only as far as phase 1, by override. No shared cloud service (PRODUCT.md, Non-Goals).

## Now
| Initiative | Track | Phase | Bet in one line | Folder |
|------------|-------|-------|-----------------|--------|
| Draw on an area capture in place | change | 5 — Build | After an area capture, the picture stays where it was on screen with the drawing toolbar right under it, and Settings choose which tools the toolbar shows. | `initiatives/area-markup/` |
| Capture core: hotkey, area/window capture, Quick Access (paused) | product | 2 — Define | — | `initiatives/capture-core/` |
| On-screen text per keyframe in the Report for AI (paused) | change | 6 — Ship | Each keyframe of a Report for AI carries the text visible on screen at that moment, so Claude reads errors and values as text instead of from a picture. | `initiatives/report-keyframe-text/` |

## Next
| Initiative | Why next | What must be true first |
|------------|----------|-------------------------|

## Later
- Nothing queued. The four items that sat here (annotation editor and OCR, recording, scrolling capture and background tool, the Screen Studio-style video editor) are built. No next direction has been set; it is Mario's call.

## Done and dropped
| Initiative | Outcome | Learning | Date |
|------------|---------|----------|------|
