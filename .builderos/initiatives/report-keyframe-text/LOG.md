# Build log — On-screen text per keyframe in the Report for AI

## Test output
**Run:** .builderos/initiatives/report-keyframe-text/evidence/runs/final-unit-tests-2026-12-12T13-21-13-278Z.json
Unit and CLI tests, `** TEST SUCCEEDED **`, 0 failures; the baseline was green.

## Performance
| Measure | Budget | Measured | Within budget | Evidence |
|---|---|---|---|---|
| Extra time per keyframe to make a report from a 30-second recording | 1 s | 0.04 s (0.60 s before, 0.64 s after, 1 keyframe) | yes | .builderos/initiatives/report-keyframe-text/evidence/runs/report-time-after-2026-12-12T13-17-57-383Z.json |

## Security review
**Run by:** a separate agent given the diff, the threat model and `SensitiveInfo.swift`, that did not write the code
| Area | Finding | What happened |
|---|---|---|
| Access control | OCR runs on the Mac on frames the app already decodes; no new permission, endpoint or process can read the text; the report is a folder the user shares on purpose | nothing to do |
| Input handling | screen text is untrusted: kept on one bullet, cut at 600 characters, labelled as page content; a `"` on screen could close the quoted line and pass for summary prose | fixed: quotes are escaped inside the line, `testQuotesOnScreenStayInsideTheLine` |
| Secrets and configuration | masking covers emails, phones, cards, IBANs, known key prefixes, JWTs, IPs and long tokens, only when "hide sensitive info when sharing" is on, which is off by default; it misses `password: …` style values and keys split across lines | kept as the spec decided (same rule as Copy for AI); the default and the password gap are raised to Mario |
| Abuse limits | one read per keyframe at utility priority, keyframes capped at 24; a failed read leaves the field out; `report.json` holds the whole text, bounded by what the screen showed | nothing to do |
| Data exposure | the text joins the frames and video that already show the same pixels unmasked; the text copy is masked only with the setting on | nothing to do in this change: redacting frames is out of scope |

## Reports
### 1 The report holds and writes screen text
**Did:** the report keeps the text of each keyframe, writes it whole in `report.json` and only the new lines, cut at 600 characters, in the summary, with a line telling the agent it is screen text and not the user's words.
**Try:** `xcodebuild test -project Screenme.xcodeproj -scheme Screenme -destination 'platform=macOS' -only-testing:ScreenmeTests/AIReportTests`
**Seen:** nothing to see: unit tests only, nothing reads the screen until slice 2.

### 2 Making a report reads each frame
**Did:** making a report reads the text of each frame it writes, masks emails, keys and cards when "hide sensitive info when sharing" is on, and leaves a frame without text when reading fails.
**Try:** `screenme report "<a recording>"`, then open `summary.md` in the report folder
**Seen:** .builderos/media/report-screen-text.png

### 3 Agents are told
**Did:** the `screenme` skill and the `inspect_report` tool description explain the `On screen:` lines and the `screenText` field.
**Try:** `screenme skill`
**Seen:** nothing to see: text written for agents, read it with `screenme skill`.

## Scope check
| Out-of-scope item (phase 4) | Built? | Note |
|---|---|---|
| Typed text, clipboard, URL per moment | no | no new event kinds |
| Browser console and network errors | no | |
| Redacting the frames and video of a report | no | frames written as before |
| Text of frames between keyframes (`zoom`, `frames`) | no | the CLI's zoom and frames are untouched |
| A setting to turn the text off | no | no new pref |
| Cloud recognition | no | Vision on the Mac |
| Making old reports again to add the text | no | version stays 2 |
