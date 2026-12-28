---
title: Scrolling and margins
description: Set the margins and scroll the region between them.
tags: [scroll, margins]
---

# Scrolling and margins

The margins bound the scroll region: rows between the top and bottom margin,
columns between the left and right one. These sequences set the margins and
scroll the region. The calls are methods of `Terminal`; rows and columns count
from 0.

| Sequence   | Form            | Call                                 |
|------------|-----------------|--------------------------------------|
| SU         | `CSI Pn S`      | `scroll_up(n)`                       |
| SD         | `CSI Pn T`      | `scroll_down(n)`                     |
| SD (kitty) | `CSI Pn + T`    | `scroll_down(n, from_history: true)` |
| SL         | `CSI Pn SP @`   | `scroll_left(n)`                     |
| SR         | `CSI Pn SP A`   | `scroll_right(n)`                    |
| DECSTBM    | `CSI Pt ; Pb r` | `set_margins(top, bottom)`           |
| DECSLRM    | `CSI Pl ; Pr s` | `set_side_margins(left, right)`      |

```crystal
term.set_margins(2, 10)       # rows 2 to 10, CSI 3 ; 11 r
term.scroll_up(3)
term.scroll_down(1)
term.margins                  # => {2, 10}
term.set_side_margins(10, 69)
term.scroll_left(2)
term.reset_margins
```

- `set_margins` and `set_side_margins` home the cursor. `set_margins` does
  nothing when *bottom* is not below *top*.
- `set_side_margins` turns `Mode::LeftRightMargins` (DECLRMM) on itself. A
  byte stream needs that mode first: without it `CSI s` saves the cursor
  (SCOSC).
- `reset_margins` puts them back at the screen's edges; `margins` and
  `side_margins` read them.
- Rows that `scroll_up` pushes off the top of the screen go to the history.
  `from_history: true` brings them back at the top on the main screen.
- IND, RI, DECFI and DECBI scroll at the margins too: see [Cursor](cursor.md).

Back to [Protocols](../protocols.md).
