---
title: Modes
description: Switch, save and restore the modes that decide how text is written and shown.
tags: [modes]
---

# Modes

Modes switch how text is written and shown. The calls are methods of
`Terminal`, and they take a `Terminal::Mode`.

| Sequence       | Form                       | Call                                            |
|----------------|----------------------------|-------------------------------------------------|
| SM, RM         | `CSI Pm h`, `CSI Pm l`     | `set_mode(mode, true)`, `set_mode(mode, false)` |
| DECSET, DECRST | `CSI ? Pm h`, `CSI ? Pm l` | `set_mode(mode, true)`, `set_mode(mode, false)` |
| XTSAVE         | `CSI ? Pm s`               | `save_modes`, `save_modes(*modes)`              |
| XTRESTORE      | `CSI ? Pm r`               | `restore_modes`, `restore_modes(*modes)`        |
| DECRQM         | `CSI ? Ps $ p`             | `mode?(mode)` (see [Reports](reports.md))       |

| `Mode`             | Sequence          | Power-on |
|--------------------|-------------------|----------|
| `Insert`           | IRM (4)           | off      |
| `Newline`          | LNM               | on       |
| `ReverseVideo`     | DECSCNM (?5)      | off      |
| `Origin`           | DECOM (?6)        | off      |
| `Autowrap`         | DECAWM (?7)       | on       |
| `CursorBlink`      | ?12               | off      |
| `CursorVisible`    | DECTCEM (?25)     | on       |
| `ReverseWrap`      | ?45               | off      |
| `LeftRightMargins` | DECLRMM (?69)     | off      |
| `PageCoupling`     | DECPCCM (?64)     | on       |
| `AltScreen`        | ?47, ?1047, ?1049 | off      |

```crystal
term.set_mode(:insert)
term.mode?(:insert) # => true
term.save_modes(:autowrap)
term.set_mode(:autowrap, false)
term.restore_modes(:autowrap)
```

- Some modes do more when they change: `Origin` homes the cursor,
  `LeftRightMargins` off resets the side margins, and `AltScreen` is the same
  as `alternate_screen=` (see [Alternate screen](alternate_screen.md)).
- `save_modes` without arguments saves every mode except `AltScreen`.
  `restore_modes` leaves alone any mode that was never saved.
- `Newline` is on by default, so `"\n"` returns to column 0. A terminal is the
  other way round, because there the PTY adds the return. `Emulator` turns
  it off, and it reads LNM (20) as a mode of its own.
- Mouse, keyboard, paste and focus modes belong to the program that reads the
  input, so they are not here. `Emulator` keeps them in its own
  `Emulator::Mode`.
- `input_method = false` keeps the input method out of keys typed while the
  terminal has the focus, for programs where keys are commands, such as vim
  in normal mode. `Emulator` reads it as mode ?737769 (foot) and its alias
  ?8441 (RLogin). It emits `Event::InputMethod`; tesserula's `View` passes it to its
  region, and `Window` turns the input method off while that region has the
  focus.

Back to [Protocols](../protocols.md).
