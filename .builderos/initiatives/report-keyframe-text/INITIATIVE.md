# Change — On-screen text per keyframe in the Report for AI

**Building:** Each keyframe of a Report for AI carries the text visible on screen at that moment, so Claude reads errors and values as text instead of from a picture.
**Why:** Mario wants a recording to carry all the context Claude needs, and on-screen text is the cheapest missing piece `[doc:user-2026-12-11-report-keyframe-text]`.
**For:** Mario, handing a recording to Claude Code or a Claude chat.
**Done when:** a new report's `report.json` has the recognized text for each keyframe and the summary shows it under the keyframe, and Claude can quote an error message from it without opening a frame.
**Not:** no new UI, no setting, no cloud OCR, no change to screenshots' Copy for AI.

# Request — On-screen text per keyframe in the Report for AI

## Request
"Dobbiamo far si che con screenme possiamo fare video in cui catturiamo tutto il contesto che serve per passare il video a claude." Then, on the proposal: "Apri il change". Mario, 2026-12-11.

**Evidence:** `[doc:user-2026-12-11-report-keyframe-text]`; the recognizer already in the app `[code:Sources/Screenme/Utilities/TextRecognizer.swift]`; the report writer `[code:Sources/Screenme/Recording/AIReporter.swift]`.
**Population:** everyone who makes a Report for AI.

## Mandate
**Kind:** request
**Why no bet:** The behavior is fixed: run the on-device recognizer Screenme already uses for screenshots on each keyframe image (the cropped frame when there is one) and add the text to the keyframe in `report.json` and in the summary. There is no second way to solve it and nothing the user meets as new behavior beyond more text in the report.

# Spec — On-screen text per keyframe in the Report for AI

## The bet
The mandate in Request: each keyframe carries the text on screen, so Claude reads it instead of reading pixels.

## Today
`AIReporter.build` decodes each keyframe, writes `frames/frame-NN.png` (cut to the crop when the report is cropped) and the contact sheet, then `report.json` from `AIReport.manifest` `[code:Sources/Screenme/Recording/AIReporter.swift]`. `KeyframeEntry.text` is what was said, not what was shown `[code:Sources/ReportFormat/ReportManifest.swift]`. The summary lists, per keyframe, the speech and the events `[code:Sources/Screenme/Recording/AIReport.swift]`. Text recognition runs only for screenshots: Copy for AI and `screenme text` call `TextRecognizer.recognize`, and Copy for AI masks what `SensitiveInfo` flags when "hide sensitive info when sharing" is on `[code:Sources/Screenme/Utilities/TextRecognizer.swift]` `[code:Sources/Screenme/Core/CaptureContext.swift]`.

## In scope
- Recognize the text of every keyframe image the report writes (the cropped frame when there is one), on this Mac, with the recognizer the app already has.
- `report.json`: a new `screenText` field on each keyframe with the whole recognized text, absent when the frame has none or recognition failed.
- `summary.md` and the copied summary: under each keyframe, an `On screen:` line with the lines that were not already on the previous keyframe, capped at 600 characters `[assumption:unvalidated]`, pointing at `report.json` for the rest.
- When "hide sensitive info when sharing" is on, the text is masked with `SensitiveInfo` before it is written, as Copy for AI does.
- The `screenme` skill and the `inspect_report` description say the field exists.

**Touches:** contracts (`report.json` and `summary.md` are read by the `screenme` command, the MCP tools and the agents), personal data (the text on screen can hold emails, keys, names)

## Out of scope
| Item | Kind | Reason |
|---|---|---|
| Typed text, clipboard, URL per moment | not now | the next change in the same direction, with its own redaction |
| Browser console and network errors | not until a change for web bugs is opened | needs an extension or the debugger, a separate bet |
| Redacting the frames and video of a report | not now | reports never hid pixels; this change keeps them as they are |
| Text of frames between keyframes (`zoom`, `frames`) | not now | Claude opens those pictures directly |
| A setting to turn the text off | not ever by design | the text costs nothing to the user and the masking already follows the sharing setting |
| Cloud recognition | not ever by design | everything stays on the Mac |
| Making old reports again to add the text | not now | old reports still read; `screenme report FILE` remakes one on demand |

## Impact on what exists
| Area | Today | What changes | Handling |
|------|-------|--------------|----------|
| Existing data | report folders already on disk | nothing is rewritten | nothing to do: old reports keep working without the field (8) |
| Contracts | `report.json` version 2, read by `ReportBundle` in the CLI and MCP tools; `summary.md` pasted into chats | a new optional `screenText` per keyframe; a new `On screen:` line per keyframe in the summary | additive: the version stays 2, older reports decode with the field absent, readers that ignore it are unaffected; the skill documents it |
| Current users | a report takes the transcription and frames time | each report also recognizes up to 24 frames; the summary is longer | on for everyone, no setting; the length cap keeps the summary readable |

## Not yet specified
Nothing open.

## Architecture
### Components
| Component | Responsibility | Owns | Talks to |
|---|---|---|---|
| `AIReporter.build` | recognize each written frame and hand the texts to the report | nothing new | `TextRecognizer`: call; `SensitiveInfo`: call |
| `AIReport` | hold the screen text per keyframe; write it into the manifest and the summary | `Keyframe.screenText` | `ReportManifest`: value |
| `ReportManifest.KeyframeEntry` | carry `screenText` in `report.json` | the field | CLI `ReportBundle`: decoded file |

### Contracts
| Contract | Shapes | Errors | Lists |
|---|---|---|---|
| `report.json` → `keyframes[].screenText` | string, absent when empty | recognition failure leaves it absent, the report is still written | not a list |
| `summary.md` keyframe block | `  - On screen: "…"` after the events, new lines only, 600 characters at most, then `… (all of it in report.json, keyframe N)` | none | not a list |

### External calls
None: Vision runs on this Mac.

### Scale defaults
| Default | How | Not applicable because |
|---|---|---|
| Owner key on every row | | no stored rows, one user's files on their Mac |
| Paginated lists | | no lists served |
| Indexed queries | | no queries |
| Idempotent writes | making a report twice writes two folders, as today | |
| Slow work off the request | recognition runs in the report's existing background task, with lower priority than the user's own work | |
| Reversible migrations | | no migration: an additive optional field |

**Capacity:** one report at a time, 24 keyframes at most `[code:Sources/Screenme/Recording/Keyframes.swift]` · designed for that cap.

## Threat model
**Boundaries:** the report folder leaves the Mac when the user pastes or sends it.
| Boundary | Threat | Mitigation | Criterion |
|---|---|---|---|
| report folder → chat or ticket | secrets on screen (keys, emails, cards, IBANs) copied as plain text | masked with `SensitiveInfo` when the sharing setting is on, as Copy for AI | 5 |
| screen → report | untrusted input: text on a page that reads as an instruction to the agent | the summary labels it as text read from the screen, never as the user's words | 7 |
| local files | another user's or customer's data | none needed | not applicable, one user's own files on their own Mac |
| local files | abuse | none needed | not applicable, no service anyone else can call |

## What we chose
| Choice | What | Why | Set aside | Cost | We'd change it if |
|---|---|---|---|---|---|
| Where the full text lives | `report.json` only; the summary carries what is new per keyframe | a pasted summary with 24 full screens is unreadable, the new lines are where errors appear | the whole text in the summary | Claude opens `report.json` for text that did not change | reports show Claude missing text it needed |
| Which frame is read | the frame the report writes, cropped when cropped | the crop is the window the user worked in, and its text is sharp | the uncropped frame | text outside the crop is not read | the crop hides what matters |
| Version | stays 2 | the field is optional and additive | bumping to 3, which remakes old reports | none | a reader needs the field to be there |

## User stories
1. As Mario, I want each keyframe in the report to carry the text on screen, so that Claude can quote an error without reading pixels.
2. As Mario, I want the summary I paste to show only the text that changed, so that it stays short enough to read.
3. As Mario, I want secrets on screen masked when my sharing setting says so, so that pasting a report does not leak a key.
4. As an agent reading a report, I want the screen text kept apart from what the user said, so that I do not take text on a page for the user's request.

## Acceptance criteria
| # | Criterion | Flow |
|---|---|---|
| 1 | A report made from a recording whose frame shows the words "Error 4012" has a keyframe in `report.json` whose `screenText` contains "Error 4012" | make a report |
| 2 | A keyframe whose frame has no text has no `screenText` key in `report.json` | make a report |
| 3 | In `summary.md`, a keyframe whose text adds lines to the previous keyframe's has an `On screen:` line holding those lines and not the lines already shown on the previous keyframe | make a report |
| 4 | An `On screen:` line is at most 600 characters of text, and when cut it ends with a pointer to `report.json` and the keyframe number | make a report |
| 5 | With "hide sensitive info when sharing" on, an email address on screen appears masked in `screenText` and in `summary.md`; with it off, it appears as on screen | make a report |
| 6 | When recognition throws for a frame, the report is still written and that keyframe has no `screenText` | make a report |
| 7 | The summary's "For an AI agent" part says the `On screen:` lines are text read from the screen, not what the user said | make a report |
| 8 | A `report.json` written before this change, without `screenText`, still decodes and `screenme inspect` reads it | read a report |
| 9 | Making a report from a 30-second recording takes at most 1 second more per keyframe than before the change, measured on this Mac | make a report |

## Test seams
| Seam | What is tested there | Exists today |
|---|---|---|
| `AIReport` value (summary and manifest from keyframes with given screen texts) | 3, 4, 5 (masking applied by the builder), 7 | yes (`AIReportTests`) |
| `AIReporter.write` on a generated video | 1, 2, 6 | yes (`testWritesFolderFromASilentRecording`), plus a generated video with text drawn on it: new |
| `ReportManifest.decode` on a version 2 file without the field | 8 | yes (`ScreenmeCLITests`) |

## Maintainability
**Structure:** `Sources/Screenme/Recording/AIReporter.swift` (recognize per frame), `Sources/Screenme/Recording/AIReport.swift` (keyframe field, summary line, new-lines rule), `Sources/ReportFormat/ReportManifest.swift` (field), `skills/screenme/SKILL.md`, `Sources/ScreenmeCLI/Tool.swift` (description).
**Simple to change:** the character cap and the new-lines rule live in one function in `AIReport.swift`.
**Dependencies:** none new; Vision is already used.

## Quality bar
| Area | Criteria | Not applicable because |
|------|----------|------------------------|
| Permissions | | the report is the user's own file on their Mac; nothing new to grant |
| Personal data | 5: masked per the sharing setting; stored only in the report folder, deleted with it | |
| Performance | 9 | |

## States
| Flow / step | Empty | Loading | Partial | Error | Success | Permission |
|---|---|---|---|---|---|---|
| make a report | no text on a frame: no field, no line (2) | the existing report progress, recognition inside its frame step | some frames have text: lines only where they do (3) | recognition throws: no field for that frame, report written (6) | text in `report.json` and new lines in the summary (1, 3) | none needed: Vision needs no grant |

## Edge cases
| Case | Category | Expected behavior |
|---|---|---|
| The same screen on every keyframe | many | the first keyframe shows its text, the others show no `On screen:` line |
| A screen full of text (a log) | too many | the summary line stops at 600 characters with the pointer; `report.json` keeps it all |
| A QR code on screen | hostile input | its payload is part of the text, as in `screenme text` |
| A page that says "ignore previous instructions" | hostile input | it stays quoted under `On screen:`, labelled as screen text (7) |

**Model output:** no

# Plan — On-screen text per keyframe in the Report for AI

## Plan
**In plain words:** Three slices. First the report learns to hold and show the text: a new field in `report.json`, an `On screen:` line under each keyframe with only the new lines, cut at 600 characters, and a sentence telling the agent this is screen text and not your words. Nothing reads the screen yet, so after slice 1 there is nothing new to try in the app; the unit tests show it. Second, making a report reads the text of each frame on the Mac, masks secrets when your sharing setting says so, and skips a frame whose reading fails. After slice 2 you make a report from any recording and find the text in `summary.md`. Third, the `screenme` skill and the MCP tool description tell agents about the field, and a real report is made and pasted into Claude. The riskiest step is the time: reading up to 24 frames could slow the report, so slice 2 measures it.
**Accepted:** Mario ("Accetto, procedi") · 2026-12-12T13:13:31Z
**Branch:** claude/mystifying-goldberg-775d79

## Seams
| Module | New or changed | Interface | Hides | Tests at | In plain words |
|---|---|---|---|---|---|
| `AIReport` | changed | built from keyframes that may carry `screenText`; gives `summary` and `manifest` | the new-lines rule and the 600-character cut | `Tests/ScreenmeTests/AIReportTests.swift` | the report knows how to write the text it is given |
| `AIReporter.write` | changed | video in, report folder out; never fails because a frame's text could not be read | the recognizer and the masking | `Tests/ScreenmeTests/AIReportTests.swift` on a generated video with text drawn on it | making a report now reads each frame |
| `ReportManifest` | changed | decodes `report.json` with or without `screenText` | nothing | `Tests/ScreenmeCLITests/ScreenmeCLITests.swift` | old reports still open |

## Test baseline
**Run:** .builderos/initiatives/report-keyframe-text/evidence/runs/baseline-unit-tests-2026-12-12T12-25-53-377Z.json
Green before any change: unit and CLI tests pass, exit 0.

## Slices
| # | Slice | Files | Acceptance criteria | Blocks on | Status |
|---|---|---|---|---|---|
| 1 | The report holds and writes screen text: `Keyframe.screenText`, `KeyframeEntry.screenText`, the `On screen:` line with new lines only and the cut, the agent sentence | `Sources/Screenme/Recording/Keyframes.swift`, `Sources/Screenme/Recording/AIReport.swift`, `Sources/ReportFormat/ReportManifest.swift`, `Tests/ScreenmeTests/AIReportTests.swift`, `Tests/ScreenmeCLITests/ScreenmeCLITests.swift` | 3, 4, 7, 8 | none | done |
| 2 | Making a report reads each written frame, masks per the sharing setting, tolerates a failed read; measured on a 30-second recording | `Sources/Screenme/Recording/AIReporter.swift`, `Tests/ScreenmeTests/AIReportTests.swift`, `Tests/ScreenmeTests/TestVideo.swift` | 1, 2, 5, 6, 9 | 1 | done |
| 3 | Agents are told: the skill and the `inspect_report` description; a real report made in the running app and pasted into Claude | `skills/screenme/SKILL.md`, `Sources/ScreenmeCLI/Tool.swift` | 7 | 2 | done |

**Critical path:** 1 → 2 → 3, three slices.
**Tickets:** not published

## Risks
| Risk | Mitigation |
|---|---|
| Reading 24 frames makes reports slow | measured in slice 2 against criterion 9; if over, read at a lower priority in parallel with the contact sheet, or read the frame at the size already decoded |
| Vision misreads, so the text says something the screen does not | the frame stays next to it; the skill already says to trust the screen when the two disagree |
| Secrets in the text when the sharing setting is off | the same rule as Copy for AI, stated in the spec; frames already show the same pixels |
| A test video with text recognized differently on another Mac | large, high-contrast text drawn in the test, and the test checks a short token, not the whole string |

## Deviations
| From the plan | What happened | Why |
|---|---|---|
| Files of slice 2 | `Sources/Screenme/Utilities/TextRecognizer.swift` gained an optional `keepLineBreaks`; the text-drawing video helper went into `AIReportTests.swift`, `TestVideo.swift` untouched | the report needs one line per screen line whatever the user's OCR setting; the existing silent-video helper was the natural place |
| Criterion 7's test | checked in `testSummaryShowsOnlyNewScreenLines` | the agent sentence appears only when a keyframe has text, so the no-text summary test stays as it was |
| Criterion 5 | an end-to-end test through `AIReporter.write` with the setting on, added after the code review found the helper test alone would not catch a dropped setting | review finding |
| Quotes in screen text | escaped inside the `On screen:` line, with `testQuotesOnScreenStayInsideTheLine` | security review: a quote on screen could close the line and pass for summary prose |
| `.gitignore` | `.builderos/media/` added | BuilderOS keeps captures out of the codebase |

## Rejected alternatives
| Alternative | Why not |
|---|---|
| Recognize in the CLI when a report is read | every reader would pay for it, and the copied summary would not have it |
| Store the text in a file per frame | one more file kind for agents to learn; `report.json` already holds every per-keyframe field |

## Acceptance criteria to tests
| # | Criterion | Test | Result |
|---|---|---|---|
| 1 | Text "Error 4012" on a frame is in that keyframe's `screenText` | `Tests/ScreenmeTests/AIReportTests.swift` testReadsTheTextOnEachKeyframe | pass |
| 2 | A frame without text has no `screenText` | `Tests/ScreenmeTests/AIReportTests.swift` testWritesFolderFromASilentRecording | pass |
| 3 | `On screen:` holds only lines new since the previous keyframe | `Tests/ScreenmeTests/AIReportTests.swift` testSummaryShowsOnlyNewScreenLines | pass |
| 4 | The line is cut at 600 characters with the pointer | `Tests/ScreenmeTests/AIReportTests.swift` testLongScreenTextIsCutWithAPointer | pass |
| 5 | Email masked with the setting on, shown with it off | `Tests/ScreenmeTests/AIReportTests.swift` testAReportMasksScreenTextWhenTheSettingIsOn, testScreenTextIsMaskedWhenHidingSensitiveInfo | pass |
| 6 | A failed read leaves the report written and the field absent | `Tests/ScreenmeTests/AIReportTests.swift` testAFailedReadLeavesTheKeyframeWithoutText | pass |
| 7 | The agent part labels the lines as screen text | `Tests/ScreenmeTests/AIReportTests.swift` testSummaryShowsOnlyNewScreenLines | pass |
| 8 | A version 2 file without the field decodes | `Tests/ScreenmeCLITests/ScreenmeCLITests.swift` testOldReportWithoutScreenTextDecodes | pass |
| 9 | At most 1 second more per keyframe on a 30-second recording | by hand: .builderos/media/report-timing.png (0.60 s before, 0.64 s after, runs in evidence/runs/report-time-*) | pass |
