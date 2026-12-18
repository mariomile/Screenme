# Change — Draw on an area capture in place

**Building:** After an area capture, the picture stays where it was on screen with the drawing toolbar right under it, and Settings choose which tools the toolbar shows.
**Why:** Every time, Mario captures an area and then draws on it; today that takes a trip through Edit `[doc:user-2026-12-18-area-markup]`.
**For:** Mario, marking up an area before pasting it.
**Done when:** Mario captures an area, draws an arrow and pastes the result without opening the editor window, and a tool hidden in Settings is gone from the toolbar.
**Not:** no second editor with its own tools, no change to window, full-screen, scrolling, repeat or agent captures.

# Request — Draw on an area capture in place

## Request
"non devo andare su modifica per andare a modificare ma mi esce subito la toolbar sotto per la parte di screen che ho preso [...] Inoltre vorrei nei setting un modo per nascondere dalla toolbar quello che non mi serve". Mario, 2026-12-18.

**Evidence:** `[doc:user-2026-12-18-area-markup]`; the editor's canvas and tools `[code:Sources/Screenme/Editor/CanvasView.swift]` `[code:Sources/Screenme/Editor/EditorViews.swift]`; the after-capture flow `[code:Sources/Screenme/Core/CaptureCoordinator.swift]`.
**Population:** everyone who captures an area.

## Mandate
**Kind:** request
**Why no bet:** Mario named the behavior: the toolbar under the captured area, at once, and a Settings list that hides tools. The canvas, the tools, the undo and the saving are the editor's, shown in another place.

# Spec — Draw on an area capture in place

## The bet
The mandate in Request: the drawing starts where the capture was taken.

## Today
An area capture is written, then shown as a Quick Access card, or opened in the editor window when "Open in editor" is on `[code:Sources/Screenme/Core/CaptureCoordinator.swift]`. The editor window centers the picture on a canvas with a margin; its toolbar holds 13 tools and no way to hide one `[code:Sources/Screenme/Editor/EditorTools.swift]` `[code:Sources/Screenme/Editor/Viewport.swift]`.

## In scope
- Capture Area and Capture Previous Area: the picture stays at the area, at actual size, the rest of that screen dimmed, a toolbar under it (above it, or inside its bottom edge, when there is no room).
- The toolbar: the tools, undo and redo, Open in Editor, Close, Copy and Done. Style controls (color, size) show in a second row for the active tool or the selection.
- It starts on the last tool used, Arrow the first time.
- Done, Return and Cmd-C: the drawings are saved into the capture, the picture is copied, the drawing closes, then the other after-capture actions run (save, pin, Quick Access) with the drawn picture.
- Esc or Close: closes without copying; the capture, with its drawings, stays in History. If they cannot be saved it says so and closes anyway.
- With nothing drawn, nothing is written again: the capture file stays as taken.
- Settings > Screenshots: "Draw on area captures right away", on by default, and a Toolbar section with a switch per tool, which applies to this toolbar and to the editor window's.
- Both settings reach agents through `AgentSetting.all`.

**Touches:** interface (the toolbar over the screen, a Settings section)

## Out of scope
| Item | Kind | Reason |
|---|---|---|
| Window, full-screen, scrolling, repeat and self-timer captures, a window picked with Space, `screenme://` links with a target, agent captures | not now | Mario asked for the area; links and agents expect no window |
| Moving or resizing the area while drawing | not now | Crop covers trimming |
| Reordering tools | not now | the request is to hide |
| Background and canvas resize under the area | not ever by design | they change the picture's size; Open in Editor has them |

## Impact on what exists
| Area | Today | What changes | Handling |
|------|-------|--------------|----------|
| Existing data | captures and edit sidecars | nothing: drawings are saved as the editor saves them | nothing to do |
| Behavior | an area capture is copied at once, plain | it is copied on Done, with the drawings | the Settings switch brings the old flow back (6) |
| Contracts | the agent settings list | one on/off setting per tool and one for the drawing | additive |
| Agent captures | refused while a capture is in progress | also refused while a drawing is open | same message as today |
| Current users | the Quick Access card shows right after an area capture | it shows after Done | the Settings switch (6) |
| Open in editor on | the editor opens after an area capture | it keeps opening, no drawing in place | the explicit setting wins (6) |

## Conflicts
None found: the request matches the second job in `PRODUCT.md` and no non-goal.

## Stack
| Layer | State |
|---|---|
| Interface | inherited: AppKit panel, SwiftUI toolbar |
| Data | inherited: edit sidecars, UserDefaults |
| Backend, hosting, accounts | not needed: local app |

## Architecture
### Components
| Component | Responsibility | Owns | Talks to |
|---|---|---|---|
| `CaptureCoordinator` | writes the capture, records it in History once written, opens the drawing, runs the after-capture actions when it is done | the busy window | `AreaMarkup`: call |
| `AreaMarkup` | the dimmed panel, canvas and toolbar over the area; answers done, closed or edit | the panel and its keys | `EditorController`: call |
| `EditorController` | document, undo, saving, the Cmd shortcuts, `finish` | `EditState` | `EditSidecar`: call |

### Contracts
| Contract | Shapes | Errors | Lists |
|---|---|---|---|
| `AreaMarkup` run | capture item, finished picture, the file being written, area and screen in; done, closed or edit (with the live controller) out; done, closed and edit all wait for the file | a failed save keeps it open on Done, not on Esc | not a list |
| tool preferences | one boolean per tool, on by default | none | 13 tools |

### External calls
None.

### Scale defaults
| Default | How | Not applicable because |
|---|---|---|
| Owner key on every row | | one user's local files |
| Paginated lists | | no lists served |
| Indexed queries | | no queries |
| Idempotent writes | saving twice writes the same file | |
| Slow work off the request | the capture is encoded off the main thread, as today | |
| Reversible migrations | | no migration |

**Capacity:** one drawing at a time · designed for that cap.

## Threat model
**Boundaries:** the picture leaves the Mac only when the user pastes or shares it, as today.
| Boundary | Threat | Mitigation | Criterion |
|---|---|---|---|
| clipboard | a plain picture copied before something private is covered | nothing is copied until Done | 3, 4 |
| local files | another user's data | none needed | not applicable, one user's own files |

## What we chose
| Choice | What | Why | Set aside | Cost | We'd change it if |
|---|---|---|---|---|---|
| Which captures draw | `capture()` builds the after-capture plan and passes it down; an empty plan replaces `quietly` | only `capture()` knows the action, the link and the repeat flag | deciding from the target | `deliver` takes a plan | another entry point needs drawing |
| How it ends | the controller calls one `finish` closure from its host instead of closing a window | one answer, never a capture left in progress | watching the window close | the editor window's host copies and closes | a third host appears |
| What is drawn on | the finished picture (notch cover, watermark), built once and given to the file and the drawing | the file and the drawing must hold the same pixels | the raw picture | none with both settings off | never |
| Hidden tools | one on/off preference per tool, generated from `ToolChoice.all` | Settings rows and agent settings come for free | one list of names | 13 keys | never |
| Where it draws | the editor's `CanvasView` and controller in a panel over the screen | one set of tools, one undo, one file format | a small separate canvas | the canvas learns to sit without a margin | the panel needs tools the editor lacks |
| Hidden tool's key | off with the button | a stray letter must not pick a tool nobody sees | keys always on | a hidden tool is reachable only from Settings | Mario wants keys without buttons |
| Esc | closes, capture kept in History | nothing lost by accident, no dialog | discarding the capture | cancelled captures stay in History | History fills with rejects |

## User stories
1. As Mario, I want the toolbar under the area I just captured, so that I draw without opening the editor.
2. As Mario, I want Return to copy the drawn picture, so that I paste it straight away.
3. As Mario, I want to hide the tools I never use.

## Acceptance criteria
| # | Criterion | Flow |
|---|---|---|
| 1 | After an area is picked, the picture shows at the area's exact position and size with the toolbar under it, and no editor window opens | draw in place |
| 2 | An area touching the bottom of the screen has the toolbar above it, and a full-height area has it inside the bottom edge | draw in place |
| 3 | Return after drawing an arrow puts the picture with the arrow on the clipboard, writes it into the capture file and closes the drawing | draw in place |
| 4 | Esc with nothing selected closes the drawing, leaves the clipboard as it was, and the capture is in History with its drawings | draw in place |
| 5 | Open in Editor opens the editor window with the drawings and their undo history, copies nothing and shows no Quick Access card | draw in place |
| 6 | With "Draw on area captures right away" off, or "Open in editor" on, an area capture does what it did before this change | draw in place |
| 7 | A tool switched off in Settings is missing from both toolbars and its letter key does nothing; an editor window already open follows when reopened | hide tools |
| 8 | Window, full-screen, scrolling, repeat, self-timer, link and agent captures never open the drawing | draw in place |
| 9 | A failed save shows an error; Done keeps the drawing open, Esc closes it, and the next capture works | draw in place |
| 10 | The toolbar shows within 300 ms of releasing the mouse on a 1000 by 700 point area, measured on this Mac | draw in place |
| 11 | The drawing opens with keyboard focus, every button has a VoiceOver title, and the toolbar's text and icons keep 4.5:1 contrast over light and dark screens | draw in place |
| 12 | Return pressed before the capture file is written still leaves the drawn picture in the file and on the clipboard | draw in place |
| 13 | With the watermark and Hide notch on, the copied picture and the file both have them | draw in place |
| 14 | Scrolling or pinching does not move the picture, and after a crop the kept part stays where it was | draw in place |

## Test seams
| Seam | What is tested there | Exists today |
|---|---|---|
| `AfterCapture.plan` with the kind of capture | 6, 8 | yes (`AfterCaptureTests`) |
| `Viewport` pinned | 1, 14 | yes (`ViewportTests`) |
| `Placement.barFrame` | 2 | no: new test |
| The drawing's finish over an `EditorController`, with a slow file | 3, 4, 5, 9, 12, 13 | no: new test |
| `ToolChoice` visible tools | 7 | no: new test |
| The running app | 1, 3, 5, 7 | by hand, with captures |

## Maintainability
**Structure:** `Sources/Screenme/Editor/AreaMarkup.swift` (the drawing over the screen), `Sources/Screenme/Editor/EditorTools.swift` (visible tools), the rest in the files that already own it.
**Simple to change:** which tools a toolbar shows is read in one place; which captures open the drawing is decided in `AfterCapture.plan`.
**Dependencies:** none new.

## Quality bar
| Area | Criteria | Not applicable because |
|------|----------|------------------------|
| Permissions | | nothing new to grant |
| Personal data | 3, 4: nothing is copied before Done | |
| Performance | 10 | |
| Accessibility | 11: keyboard, focus and contrast | |

**Messages:** none, the app sends nothing.

## Domain model
Not applicable: no new entity; a capture and its edit sidecar stay as they are.

## States
| Flow / step | Empty | Loading | Partial | Error | Success | Permission |
|---|---|---|---|---|---|---|
| draw in place | nothing drawn: Done copies the plain picture (3) | the picture shows from memory while the file is written | every tool hidden: undo, Copy and Done stay (7) | the save fails: error, drawing stays (9) | copied and closed (3) | the existing screen recording check |
| hide tools | all tools hidden is allowed (7) | none | some hidden (7) | none: a local preference | both toolbars follow (7) | none needed |

## Edge cases
| Case | Category | Expected behavior |
|---|---|---|
| An area smaller than the toolbar | too small | the toolbar is centered under it and kept inside the screen |
| A new capture shortcut while drawing | twice | ignored, as during any capture |
| The display is unplugged while drawing | interrupted | the drawing closes as with Esc, the capture stays in History |

**Model output:** no

# Plan — Draw on an area capture in place

## Plan
**In plain words:** Four slices. First, a preparation with nothing new to see: the editor learns to finish through whoever hosts it, its shortcuts become reusable, and the coordinator decides up front what follows each capture. Then, capturing an area leaves the picture where it was, with the toolbar under it; you draw, press Return and paste. That is the part you use every time, and you try it before the rest. Third, Settings get a switch per tool, and both toolbars follow it. Fourth, the Open in Editor button, the switch that turns the whole thing off, and the architecture document. The riskiest step is the second: the picture must sit exactly over the pixels it was taken from, on Retina and on a second screen, or it visibly jumps.
**Accepted:** Mario ("Accetto, procedi") · 2026-12-18T14:16:01Z
**Branch:** area-markup

## Seams
| Module | New or changed | Interface | Hides | Tests at | In plain words |
|---|---|---|---|---|---|
| `EditorController` host | changed | `finish` with how it ended; the editor window and the drawing each supply it | who closes what | `Tests/ScreenmeTests/EditorFinishTests.swift` | the editor no longer assumes a window |
| `AreaMarkup` | new | an area capture in; done, closed or edit out | the panel, the dimming, the keys | `Tests/ScreenmeTests/AreaMarkupTests.swift` | the drawing over the screen |
| `Viewport` | changed | fitted, as today, or pinned: actual size, no pan or zoom, a crop stays put | the placement math | `Tests/ScreenmeTests/ViewportTests.swift` | the editor's canvas, reused in place |
| `AfterCapture` | changed | built in `capture()`, passed to `deliver`; says whether to draw first | the settings behind it | `Tests/ScreenmeTests/AfterCaptureTests.swift` | decides card, editor or drawing |
| Visible tools | new | the tools a toolbar shows | how the choice is stored | `Tests/ScreenmeTests/EditorToolbarTests.swift` | which buttons you kept |

## Test baseline
**Run:** .builderos/initiatives/area-markup/evidence/runs/baseline-unit-tests-2026-12-18T13-44-56-792Z.json
Green before any change: unit and CLI tests pass, exit 0.

## Slices
| # | Slice | Files | Acceptance criteria | Blocks on | Status |
|---|---|---|---|---|---|
| 1 | Preparation, same behavior: `finish` closure, shortcuts on the controller, the plan passed from `capture()` in place of `quietly`, the finished picture built once | `Sources/Screenme/Editor/EditorController.swift`, `Sources/Screenme/Editor/EditorExport.swift`, `Sources/Screenme/Editor/AnnotationEditor.swift`, `Sources/Screenme/Core/CaptureCoordinator.swift`, tests | 13 | none | todo |
| 2 | Draw in place: pinned canvas, Return, Esc, the three endings | `Sources/Screenme/Editor/AreaMarkup.swift`, `Sources/Screenme/Editor/CanvasView.swift`, `Sources/Screenme/Editor/Viewport.swift`, `Sources/Screenme/Editor/EditorViews.swift`, `Sources/Screenme/Core/CaptureCoordinator.swift`, tests | 1, 2, 3, 4, 8, 9, 10, 11, 12, 14 | 1 | todo |
| 3 | Choose the tools in Settings, for both toolbars | `Sources/Screenme/Editor/EditorTools.swift`, `Sources/Screenme/Editor/EditorStore.swift`, `Sources/Screenme/UI/Settings/ScreenshotsPane.swift`, `Sources/Screenme/Core/Agent/AgentSettings.swift`, tests | 7 | 2 | todo |
| 4 | Open in Editor button, the on/off switch, the architecture document | `Sources/Screenme/UI/Components.swift`, `Sources/Screenme/Core/Prefs.swift`, `docs/ARCHITECTURE.md`, tests | 5, 6 | 2 | todo |

**Critical path:** 1 → 2 → 4, with 3 after 2.
**Tickets:** not published

## Risks
| Risk | Mitigation |
|---|---|
| The picture shifts from where it was on screen | compare a screenshot before and after on Retina, in slice 2 |
| Giving focus back after the picker delays the toolbar | measured first in slice 2; skip the hand-back for captures that draw if it breaks criterion 10 |
| The color panel or an error opens under the dimmed panel | checked by hand in slice 2 when the panel level is chosen |
| The panel takes the keyboard from the app behind | `FocusKeeper` gives it back on close, as the picker does |
| Copy now waits for Done | Return is one key; the Settings switch restores the old flow |

## Acceptance criteria to tests
| # | Criterion | Test | Result |
|---|---|---|---|
| 1 | Exact position, toolbar under | `ViewportTests`, by hand | pending |
| 2 | Toolbar above or inside | `AreaMarkupTests` | pass |
| 3 | Return copies, writes, closes | `AreaMarkupTests`, by hand | pending |
| 4 | Esc keeps the capture, not the clipboard | `AreaMarkupTests` | pending |
| 5 | Open in Editor keeps drawings | by hand | pending |
| 6 | Old flow with the switch off | `AfterCaptureTests` | pass |
| 7 | Hidden tools gone from both toolbars | `EditorToolbarTests`, by hand | pending |
| 8 | Other captures unchanged | `AfterCaptureTests` | pending |
| 9 | Failed save keeps the drawing | `AreaMarkupTests` | pending |
| 10 | Toolbar within 300 ms | by hand, measured | pending |
| 11 | Focus, VoiceOver titles, contrast | by hand | pending |
| 12 | Return before the file is written | `AreaMarkupTests` | pending |
| 13 | Watermark and notch cover kept | `AreaMarkupTests` | pending |
| 14 | Scroll and crop keep the place | `ViewportTests` | pass |
