---
title: Reset
description: Put a terminal back as it was made, or reset only its state.
tags: [reset]
---

# Reset

A reset puts a terminal back as it was made, either all of it or only its
state. The calls are methods of `Terminal`.

| Sequence | Form      | Call         |
|----------|-----------|--------------|
| RIS      | `ESC c`   | `reset`      |
| DECSTR   | `CSI ! p` | `soft_reset` |

```crystal
term.soft_reset # keeps the text
term.reset      # as new
```

- `reset` puts everything back: text, history, images, glyphs, colors, modes,
  pages, status line, extra cursors, contexts and what the host was told.
  Selection, search and copy mode end.
- `soft_reset` leaves the text alone. It resets the margins, the pen, the pen
  stack, protection, character sets, the saved cursor and smooth regions, and
  these modes: `Insert`, `Origin` and `LeftRightMargins` go off,
  `CursorVisible` and `Autowrap` go on.
- `soft_reset` turns wrapping on, where DEC's DECSTR turns it off.
- After `reset`, `Mode::Newline` is on. `Emulator` turns it off again and
  resets its own state, such as keyboard and mouse modes.

Back to [Protocols](../protocols.md).
