---
title: Synchronized output
description: Hold back changes and show them all in one frame.
tags: [synchronized-output, frames]
---

# Synchronized output

A terminal can hold back what it shows while a program changes the screen,
then show every change in one frame. The calls are methods of `Terminal`.

| Sequence                  | Form                           | Call                         |
|---------------------------|--------------------------------|------------------------------|
| mode 2026                 | `CSI ? 2026 h`, `CSI ? 2026 l` | `begin_update`, `end_update` |
| pending mode (older form) | `DCS = 1 s`, `DCS = 2 s`       | `begin_update`, `end_update` |

```crystal
term.update do |t|
  t.erase_display(:all)
  t.move_to(0, 0)
  t.write("drawn at once")
end

term.begin_update
term.write("in parts")
term.end_update
```

- `update` shows what its block changed in one frame, even if a frame is drawn
  while the block runs. Blocks can nest; the frame comes when the outermost
  block ends.
- `begin_update` and `end_update` are for changes that do not fit in one block.
  Every `begin_update` needs its `end_update`, so `update` is safer.
- `Emulator` ends an update that a program holds for longer than 1 second.
  Nothing here does that, so an update left open holds back the screen
  forever.

Back to [Protocols](../protocols.md).
