---
title: Protocols
description: Find the guide and the call for each escape sequence.
tags: [protocols, escape-sequences, reference]
---

# Protocols

Every feature of the escape sequences below is a method of `Terminal`, unless it
says otherwise. Positions count from 0, *x* before *y*, where the sequences count
from 1, row first. Each guide lists the sequences, their form and the call.

| Guide                                                   | Escape sequences                                                                                                                  |
|---------------------------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------|
| [Text](protocols/text.md)                               | text, C0 controls, REP                                                                                                            |
| [SGR](protocols/sgr.md)                                 | SGR, XTPUSHSGR, XTPOPSGR                                                                                                          |
| [Cursor](protocols/cursor.md)                           | CUP, HVP, CUU, CUD, CUF, CUB, CNL, CPL, CHA, HPA, HPR, VPA, VPR, IND, RI, NEL, DECBI, DECFI, DECSC, DECRC, SCOSC, SCORC, DECSCUSR |
| [Tabs](protocols/tabs.md)                               | HT, CHT, CBT, HTS, TBC, DECST8C, DECTABSR                                                                                         |
| [Editing](protocols/editing.md)                         | ICH, DCH, ECH, IL, DL, DECIC, DECDC                                                                                               |
| [Erasing](protocols/erasing.md)                         | EL, ED, DECSEL, DECSED, DECSCA                                                                                                    |
| [Scrolling](protocols/scrolling.md)                     | SU, SD, SL, SR, DECSTBM, DECSLRM                                                                                                  |
| [Rectangles](protocols/rectangles.md)                   | DECFRA, DECERA, DECSERA, DECCRA, DECCARA, DECRARA, DECSACE                                                                        |
| [Line size](protocols/line_size.md)                     | DECDWL, DECDHL, DECSWL, DECALN                                                                                                    |
| [Character sets](protocols/charsets.md)                 | SCS, SO, SI, LS2, LS3, LS1R, LS2R, LS3R, SS2, SS3, DECCIR, DECRSPS                                                                |
| [Modes](protocols/modes.md)                             | SM, RM, DECSET, DECRST, XTSAVE, XTRESTORE, ?737769, ?8441                                                                         |
| [Alternate screen](protocols/alternate_screen.md)       | modes 1049, 47, 1047, 1048                                                                                                        |
| [Pages and status line](protocols/pages.md)             | NP, PP, PPA, PPR, PPB, DECSSDT, DECSASD                                                                                           |
| [Synchronized output](protocols/synchronized_output.md) | mode 2026, `DCS = 1 s`, `DCS = 2 s`                                                                                               |
| [Reset](protocols/reset.md)                             | RIS, DECSTR                                                                                                                       |
| [Reports](protocols/reports.md)                         | DSR, DA, DECRQM, XTGETTCAP, …                                                                                                     |
| [Colors](protocols/colors.md)                           | OSC 4, 5, 10-14, 17, 19, 21, 104…, 30001, 30101, XTPUSHCOLORS, XTPOPCOLORS, XTREPORTCOLORS                                        |
| [Multiple cursors](protocols/multiple_cursors.md)       | kitty multiple cursors                                                                                                            |
| [Titles](protocols/titles.md)                           | OSC 0, 1, 2, XTWINOPS 22, 23                                                                                                      |
| [App id](protocols/app_id.md)                           | OSC 176                                                                                                                           |
| [Window and bell](protocols/window.md)                  | XTWINOPS, DECSLPP, DECSCPP, DECCOLM, DECSNLS, DECLL, DECSWBV, DECSMBV, BEL                                                        |
| [Hyperlinks](protocols/hyperlinks.md)                   | OSC 8, 5525                                                                                                                       |
| [Sized text](protocols/sized_text.md)                   | OSC 66                                                                                                                            |
| [Images](protocols/images.md)                           | kitty graphics (ids, placements, virtual placements, indexed colors, reading), sixel, OSC 1337 `File`                             |
| [Glyphs](protocols/glyphs.md)                           | glyph protocol (APC 25a1), DECDLD                                                                                                 |
| [Smooth scrolling](protocols/smooth_scrolling.md)       | OSC 2254                                                                                                                          |
| [Clipboard](protocols/clipboard.md)                     | OSC 52, 5522                                                                                                                      |
| [Contexts](protocols/contexts.md)                       | OSC 3008                                                                                                                          |
| [Shell integration](protocols/shell_integration.md)     | OSC 133, 633, SetMark                                                                                                             |
| [Working directory](protocols/working_directory.md)     | OSC 7, 9;9, 633 `P;Cwd`, 1337 `CurrentDir`                                                                                        |
| [Notifications](protocols/notifications.md)             | OSC 9, 99 (icons, buttons, sounds, answers), 777                                                                                  |
| [Program status](protocols/program_status.md)           | OSC 7501, OSC 9;4                                                                                                                 |
| [Pointer shape](protocols/pointer_shape.md)             | OSC 22                                                                                                                            |
| [User variables and badge](protocols/user_vars.md)      | OSC 1337 `SetUserVar`, `SetBadgeFormat`                                                                                           |
| [Program resume](protocols/resume.md)                   | OSC 7577                                                                                                                          |

## Without a call

- Keyboard, mouse, paste and focus encodings: the host has the typed events;
  `Emulator#key`, `#text`, `#paste` and `#mouse` encode them.
- Drag and drop (OSC 72), activation tokens (OSC 5524) and theme changes:
  the host has them.
- Right-to-left layout and its controls (mode 2501, BDSM, SCP): not supported.
- kitty remote control (DCS `@kitty-cmd`): not read; programs cannot drive
  the terminal.
- ReGIS and Tektronix drawing: `place_image`. Printing (MC): print `text`.
- Kitty chunks and quotas: you hold the whole `Image`.
- Scroll speed (DECSCLM, DECSSCLS): `smooth_region` scrolls as fast as you call
  it.
- What only a byte stream needs: conformance levels (DECSCL), 8-bit controls and
  GR character sets, VT52 mode, user-defined keys (DECUDK), checksums, tmux
  control mode and file transfer (OSC 5113, which `Emulator` handles).

`VTUtil::Emulator` reads the escape sequences of a program and makes these calls;
see [Escape sequences](vt.md).

## Differences from a terminal

- `"\n"` also returns to the first column, which for programs the PTY does.
  `set_mode(:newline, false)` moves straight down.
- Images show over the text unless `layer:` says otherwise.
- `soft_reset` leaves wrapping on, where DECSTR turns it off.
- Escape sequences in text given to `write` are not read.
