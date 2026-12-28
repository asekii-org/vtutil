---
title: Escape sequences
description: Turn the escape sequences of a program into terminal calls, and answer it.
tags: [emulator, escape-sequences, xterm, kitty]
---

# Escape sequences

`VTUtil::Emulator` reads the escape sequences of xterm, DEC and kitty and turns
them into calls of a `Terminal`. The program gets its keyboard, mouse, pastes
and reports as the bytes it expects.

| Require            | Gives                                                   |
|--------------------|---------------------------------------------------------|
| `vtutil/vt`        | `Emulator`: bytes in, terminal calls and replies out    |
| `vtutil/vt/report` | `Report`: the status and resume reports a program sends |

## Feeding it

An `Emulator` needs no screen and no program. To show one in a window, see
[tesserula](https://github.com/asekii-org/tesserula/blob/main/guides/vt.md).

```crystal
require "vtutil"

term = VTUtil::Terminal.new(80, 24)
emulator = VTUtil::Emulator.new(term)
emulator.feed("\e[1mhello\r\n\e[6n")
term.row_text(0)                 # => "hello"
String.new(emulator.take_output) # => "\e[2;1R"
```

- `feed` takes bytes; `take_output` or `on_output` gives the replies.
- `Emulator::Options` turns on reading the clipboard or the title, file
  transfer and opening URLs; all are off by default.
- What a program wants that is not the terminal's goes to callbacks of the
  emulator: `on_drag`, `on_tmux`, `on_activation`, `on_resume`,
  `on_signal_key`, `on_clipboard_ask`.
- A drag from a program on another machine (OSC 72 with a different machine
  id) asks it for the files of its URI list and hands the target copies in a
  temporary directory, kept until the next such drag. `drag_finished` passes
  on the action the target confirmed, which programs need before deleting
  what they moved.

## Captures

`capture` writes the screen as the escape sequences that recreate it; fed to
the emulator of a fresh terminal of the same size, it gives the same rows,
history, marks and cursor:

```crystal
copy = VTUtil::Emulator.new(VTUtil::Terminal.new(term.cols, term.rows))
copy.feed(emulator.capture(state: true))
```

- `history: false` leaves the history out.
- `state: true` adds the titles, the alternate screen when in use, keyboard
  protocol flags, modes and margins: what a mirror of the program needs.
- `images: true` adds the images, placements and animations as kitty
  graphics, with a private key `K` for what kitty graphics cannot say
  (images kept by no id, their shape and layer).
- `state: true` also carries the colors the program changed.
- `Terminal#html` writes the screen as HTML.

`save` writes all of it to a file, compressed and versioned; `load` puts it
back, the terminal's size included, and raises `Emulator::SaveError` for
anything else:

```crystal
File.open("session.tvt", "w") { |file| emulator.save(file) }
File.open("session.tvt") { |file| emulator.load(file) }
```

## What it reads

- VT100 to VT500: cursor, editing, margins, tabs, character sets, modes,
  reports, rectangles, pages, the status line and VT52
- xterm: SGR with colors and underline styles, mouse tracking and encodings,
  bracketed paste, focus, titles, window operations, color queries, XTGETTCAP,
  XTVERSION, XTPUSHSGR, modifyOtherKeys
- kitty: keyboard, graphics with animation, unicode placeholders, indexed
  colors and reading, notifications (OSC 99), file
  transfer with deltas (`kitten transfer --transmit-deltas`), clipboard, pointer shapes, sized text, multiple cursors, color
  schemes, detailed mouse events (5523) with the scrolling device and gesture
- Sixel and iTerm2 images; the glyph protocol
- Hyperlinks (OSC 8), shell integration (OSC 7, 133, 633), systemd contexts
  (OSC 3008), notifications and progress (OSC 9, 777), clipboard (OSC 52), the
  app id (OSC 176)
- Synchronized output (2026), smooth scrolling regions (2254), drag and drop
  (OSC 72), activation tokens (5524), opening URLs (5525), program status
  (7501), program resume (OSC 7577), tmux control mode

[Protocols](protocols.md) lists the call each sequence becomes.
