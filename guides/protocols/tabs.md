---
title: Tab stops
description: Set and clear tab stops, and jump to them.
tags: [tabs, cursor]
---

# Tab stops

Tab stops are columns the cursor jumps to. The calls are methods of
`Terminal`; columns count from 0.

| Sequence  | Form                 | Call                      |
|-----------|----------------------|---------------------------|
| HT, CHT   | 0x09, `CSI Pn I`     | `tab`, `tab(n)`           |
| CBT       | `CSI Pn Z`           | `back_tab(n)`             |
| HTS       | `ESC H`              | `set_tab`                 |
| TBC       | `CSI 0 g`, `CSI 3 g` | `clear_tab`, `clear_tabs` |
| DECST8C   | `CSI ? 5 W`          | `reset_tabs`              |
| DECTABSR  | `DCS 2 $ u … ST`     | `tab_stops`               |
| DECRSPS 2 | `DCS 2 $ t … ST`     | `tab_stops=`              |

```crystal
term.clear_tabs
term.tab_stops = [2, 10, 30]
term.move_to(0, 0)
term.tab                     # to column 2
term.tab(2)                  # to column 30
term.back_tab                # to column 10
term.set_tab                 # HTS at the cursor's column
term.reset_tabs              # every 8 columns again
```

- A terminal starts with a stop every 8 columns. `reset_tabs(every)` sets a
  stop every *every* columns and no others.
- `tab_stops=` drops columns outside the screen.
- Counts below 1 act as 1. Without a stop further on, `tab` goes to the right
  margin.

Back to [Protocols](../protocols.md).
