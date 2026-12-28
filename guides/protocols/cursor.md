---
title: Cursor
description: Move the cursor, save it and set its shape.
tags: [cursor, movement]
---

# Cursor

These sequences move the cursor, save it and set its shape. The calls are
methods of `Terminal`; positions count from 0, *x* before *y*, where the
sequences count from 1, row first.

| Sequence     | Form                             | Call                                |
|--------------|----------------------------------|-------------------------------------|
| CUP, HVP     | `CSI Pl ; Pc H`, `CSI Pl ; Pc f` | `move_to(x, y)`                     |
| CUU          | `CSI Pn A`                       | `cursor_up(n)`                      |
| CUD, VPR     | `CSI Pn B`, `CSI Pn e`           | `cursor_down(n)`                    |
| CUF, HPR     | `CSI Pn C`, `CSI Pn a`           | `cursor_forward(n)`                 |
| CUB          | `CSI Pn D`                       | `cursor_back(n)`                    |
| CNL, CPL     | `CSI Pn E`, `CSI Pn F`           | `next_line(n)`, `previous_line(n)`  |
| CHA, HPA     | `CSI Pc G`, `` CSI Pc ` ``       | `column = x`                        |
| VPA          | `CSI Pl d`                       | `row = y`                           |
| CR, BS       | 0x0d, 0x08                       | `carriage_return`, `backspace`      |
| IND, RI, NEL | `ESC D`, `ESC M`, `ESC E`        | `index`, `reverse_index`, `newline` |
| DECBI, DECFI | `ESC 6`, `ESC 9`                 | `back_index`, `forward_index`       |
| DECSC, SCOSC | `ESC 7`, `CSI s`                 | `save_cursor`                       |
| DECRC, SCORC | `ESC 8`, `CSI u`                 | `restore_cursor`                    |
| DECSCUSR     | `CSI Ps SP q`                    | `cursor_style=`                     |

```crystal
term.move_to(10, 2)              # CSI 3 ; 11 H
term.cursor_forward(3)
term.column = 0
term.save_cursor
term.move_to(79, 0)
term.write("x")
term.wrap_pending?               # => true: the next character goes to row 1
term.restore_cursor
term.cursor_style = :steady_bar  # CSI 6 SP q
term.cursor                      # => {0, 2}
```

- Counts below 1 act as 1. Moves stop at the margins, and positions past the
  edges at the edges. With `Mode::Origin` (DECOM) positions count from the
  margins.
- `index` and `reverse_index` scroll the region at its bottom and top margin,
  `forward_index` and `back_index` at its right and left one.
- `save_cursor` keeps the place, pen, hyperlink, protection, character sets
  and `Mode::Origin`. `restore_cursor` without a save homes the cursor with
  the default pen. `CSI s` is SCOSC only while left and right margins are
  off; with them it sets them ([Scrolling](scrolling.md)).
- `wrap_pending?` tells whether the last column was just written;
  `wrap_pending=` sets it, as restoring a cursor report (DECRSPS) does.
- `CursorStyle` follows DECSCUSR's numbers; `Default` (0) is the host's
  choice. Hiding the cursor (DECTCEM) is `cursor_visible=`.

Back to [Protocols](../protocols.md).
