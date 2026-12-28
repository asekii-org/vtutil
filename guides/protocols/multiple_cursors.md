---
title: Multiple cursors
description: Show more cells as cursors, for editors with several places to type.
tags: [cursor, multiple-cursors, kitty]
---

# Multiple cursors

kitty's multiple cursors show more cells as cursors, for editors with more than
one place to type. The calls are methods of `Terminal`.

| Sequence          | Form                                                 | Call                         |
|-------------------|------------------------------------------------------|------------------------------|
| set               | `CSI > shape ; 2 : y : x ; … SP q`                   | `add_cursor(x, y, style)`    |
| set at the cursor | `CSI > shape ; 0 SP q`                               | `add_cursor(*cursor, style)` |
| set in rectangles | `CSI > shape ; 4 : top : left : bottom : right SP q` | `add_cursor` per cell        |
| remove            | `CSI > 0 ; 2 : y : x SP q`                           | `remove_cursor(x, y)`        |
| remove all        | `CSI > 0 ; 4 SP q`                                   | `clear_cursors`              |

```crystal
term.add_cursor(4, 2)                 # the cursor's style
term.add_cursor(10, 2, :steady_bar)
term.remove_cursor(4, 2)
term.clear_cursors
```

- *style* is a `CursorStyle`. `Default` takes the style of the cursor.
  `Emulator` maps kitty's shapes 1, 2, 3 and 29 to `SteadyBlock`,
  `SteadyBar`, `SteadyUnderline` and `Default`.
- `add_cursor` raises `IndexError` outside the screen.
- Extra cursors stay on their cells when the text scrolls. They go away when
  the terminal resizes, switches between the main and the alternate screen,
  or resets.
- kitty's color settings for extra cursors (30, 40) and its reports (100, 101)
  are handled by `Emulator`.

Back to [Protocols](../protocols.md).
