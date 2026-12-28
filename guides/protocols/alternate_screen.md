---
title: Alternate screen
description: Switch to a second screen without history, and back.
tags: [screen, modes]
---

# Alternate screen

Full-screen programs draw on a second screen. It has no history, and the main
screen comes back as it was. The calls are methods of `Terminal`.

| Sequence  | Form                           | Call                                                  |
|-----------|--------------------------------|-------------------------------------------------------|
| mode 1049 | `CSI ? 1049 h`, `CSI ? 1049 l` | `alternate_screen = true`, `alternate_screen = false` |
| mode 1047 | `CSI ? 1047 h`, `CSI ? 1047 l` | `switch_screen(on, clear: !on)`                       |
| mode 47   | `CSI ? 47 h`, `CSI ? 47 l`     | `switch_screen(on)`                                   |
| mode 1048 | `CSI ? 1048 h`, `CSI ? 1048 l` | `save_cursor`, `restore_cursor`                       |

```crystal
term.alternate_screen = true # blank, cursor saved
term.write("full screen")
term.alternate_screen = false # main screen and cursor as they were
term.alternate_screen?        # => false

term.switch_screen(true, cursor: true, clear: true)
term.switch_screen(false, cursor: true)
```

- `alternate_screen=` acts as mode 1049 does. It saves the cursor and clears
  the alternate screen on the way in, and brings the cursor back on the way
  out.
- `switch_screen` acts as modes 47 and 1047 do. The cursor stays where it is,
  unless *cursor* saves it on the way in and restores it on the way out. The
  alternate screen keeps its text, unless *clear* clears it.
- Leaving the alternate screen removes its images. Extra cursors and smooth
  regions are removed whenever the screen changes. `page:` and pages do
  not apply on the alternate screen.

Back to [Protocols](../protocols.md).
