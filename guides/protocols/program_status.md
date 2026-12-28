---
title: Program status
description: Report whether a program works, waits or is done, with its progress.
tags: [status, progress, osc-7501]
---

# Program status

Programs report whether they work, wait for the user or are done, with a
progress. The calls are methods of `Terminal`.

| Sequence           | Form                                                            | Call                                                                  |
|--------------------|-----------------------------------------------------------------|-----------------------------------------------------------------------|
| OSC 7501           | `OSC 7501 ; state=working:id=build:progress=40:title=BASE64 ST` | `report_status(state, id:, kind:, progress:, app:, title:, message:)` |
| OSC 7501 `clear`   | `OSC 7501 ; state=clear:id=build ST`                            | `clear_status(id)`                                                    |
| OSC 9 ; 4 (ConEmu) | `OSC 9 ; 4 ; STATE ; PROGRESS ST`                               | `report_status` for id `""`                                           |

```crystal
term.report_status(:working, progress: 40, title: "Compiling")
term.report_status(:blocked, id: "agent", kind: :question, message: "Overwrite?")
term.statuses # the last changed last
term.clear_status("agent")
term.clear_status
```

- States are `Idle`, `Working`, `Done`, `Blocked` and `Error`; kinds of
  `Blocked` are `Permission`, `Question` and `Auth`. Progress is 0-100.
- OSC 9;4 states: 0 clears, 1 working with progress, 2 error, 3 working without
  progress, 4 blocked. After the first OSC 7501, `Emulator` ignores OSC 9;4
  until a reset.
- OSC 7501 ids are up to 8 names joined by `/`; clearing an id clears those
  below it. Title and message come base64-encoded.
- Each change emits `Event::StatusChanged`, with nil for a cleared status. Your
  app acts on it; see [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).
- Tesserula's `View` draws the progress of the status with id `""` as a line
  along its top: blue while working, yellow while blocked, red across all on
  an error.
- `Emulator` drops unfinished statuses at a new prompt and when the program
  exits, and finished ones on `Emulator#dismiss_statuses`.
- A program written in Crystal builds reports with `Report.status` and
  `Report.clear_status` (`require "vtutil/vt/report"`), which raise
  for one a terminal would drop.

Back to [Protocols](../protocols.md).
