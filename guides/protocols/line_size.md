---
title: Line size
description: Show a row in double width or double height.
tags: [line-size, double-width, double-height]
---

# Line size

These sequences make the cursor's row double width, or one half of double
height text. The calls are methods of `Terminal`.

| Sequence | Form      | Call                         |
|----------|-----------|------------------------------|
| DECSWL   | `ESC # 5` | `line_size = :single`        |
| DECDWL   | `ESC # 6` | `line_size = :double_width`  |
| DECDHL   | `ESC # 3` | `line_size = :double_top`    |
| DECDHL   | `ESC # 4` | `line_size = :double_bottom` |
| DECALN   | `ESC # 8` | `alignment_test`             |

```crystal
term.move_to(0, 0)
term.line_size = :double_top
term.write("Big")
term.move_to(0, 1)
term.line_size = :double_bottom
term.write("Big")
term.move_to(0, 2)
term.line_size = :double_width
term.write("Wide")
term.line_size # => DoubleWidth
```

- Double height text takes two rows: write the same text in the top half and
  the bottom half.
- A double size row holds half the columns, and loses the cells past them.
- `alignment_test` fills the screen with `E` for adjusting it.

Back to [Protocols](../protocols.md).
