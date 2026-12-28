---
title: Rectangles
description: Fill, erase, copy and restyle a rectangle of cells.
tags: [rectangles, editing]
---

# Rectangles

These sequences fill, erase, copy and change the attributes of a rectangle of
cells. The calls are methods of `Terminal` and take a `Terminal::Rect`: *x*,
*y*, *width* and *height* from 0, where the sequences give top, left, bottom
and right from 1.

| Sequence | Form                                                    | Call                                                           |
|----------|---------------------------------------------------------|----------------------------------------------------------------|
| DECFRA   | `CSI Pch ; Pt ; Pl ; Pb ; Pr $ x`                       | `fill_rect(char, rect)`                                        |
| DECERA   | `CSI Pt ; Pl ; Pb ; Pr $ z`                             | `erase_rect(rect)`                                             |
| DECSERA  | `CSI Pt ; Pl ; Pb ; Pr $ {`                             | `erase_rect(rect, selective: true)`                            |
| DECCRA   | `CSI Pts ; Pls ; Pbs ; Prs ; Pps ; Ptd ; Pld ; Ppd $ v` | `copy_rect(rect, x, y, from_page:, to_page:)`                  |
| DECCARA  | `CSI Pt ; Pl ; Pb ; Pr ; Ps… $ r`                       | `restyle(rect) { … }`, `change_attributes(rect, set:, clear:)` |
| DECRARA  | `CSI Pt ; Pl ; Pb ; Pr ; Ps… $ t`                       | `reverse_attributes(rect, flip)`                               |
| DECSACE  | `CSI Ps * x`                                            | `stream_attributes=`                                           |

```crystal
area = VTUtil::Terminal::Rect.new(2, 1, 10, 3) # columns 2-11, rows 1-3
term.fill_rect('#', area)
term.change_attributes(area, set: VTUtil::Attr::Bold | VTUtil::Attr::Reverse)
term.reverse_attributes(area, VTUtil::Attr::Underline)
term.copy_rect(area, 20, 1)
term.erase_rect(area)
```

- `fill_rect` writes with the pen's style.
- With `Mode::Origin` the rectangle counts from the margins, as the cursor
  does.
- DECCARA takes any SGR parameter, as kitty extends it (colors too); its 0
  takes away only bold, underline, blink, reverse and invisible. `restyle`
  gives each cell the style its block returns.
- `change_attributes` and `reverse_attributes` change only bold, underline,
  blink, reverse and invisible; DECRARA flips only those (SGR 0, 1, 4, 5, 7
  and 8).
- `stream_attributes = true` (DECSACE 0 or 1; 2 is `false`) makes them cover
  the text from the first cell to the last as it wraps, instead of the
  rectangle.
- `copy_rect` pages count from 0, the cursor's page by default.
- DECRQCRA's checksum has no call; read the cells instead.

Back to [Protocols](../protocols.md).
