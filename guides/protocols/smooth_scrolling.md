---
title: Smooth scrolling
description: Scroll a region by pixels.
tags: [scroll, smooth-scrolling, osc-2254]
---

# Smooth scrolling

A smooth region scrolls its cells by pixels. The program writes the lines that
come in at its edges. The calls are methods of `Terminal` and
`Terminal::SmoothRegion`.

| Sequence       | Form                                                 | Call                                                                           |
|----------------|------------------------------------------------------|--------------------------------------------------------------------------------|
| define (`a=d`) | `OSC 2254 ; a=d:i=1:x=1:y=3:w=0:h=10:o=v:k=1:p=0 ST` | `smooth_region(x, y, width:, height:, vertical:, capacity:, scrollback:, id:)` |
| scroll (`a=s`) | `OSC 2254 ; a=s:i=1:d=8 ST`, or `P=` to a position   | `smooth_region?(id)`, `#scroll_by`, `#scroll_to`                               |
| remove (`a=r`) | `OSC 2254 ; a=r:i=1 ST`, all without `i`             | `SmoothRegion#remove`, `smooth_regions`                                        |
| query (`a=q`)  | `OSC 2254 ; a=q:i=1 ST`                              | `#position`, `#offset`, `#kept_before`, `#kept_after`                          |

The sequence counts *x* and *y* from 1; the calls from 0. `w=0` and `h=0` reach
the screen's edge, as a size left out does.

```crystal
region = term.smooth_region(0, 2, height: 10, id: 1)
if region.scroll_by(5) > 0 # lines that came in at the far edge
  term.move_to(0, 11)
  term.write("the line coming in")
end
term.smooth_region?(1) # => region
region.position        # pixels scrolled in all
region.offset          # pixels past whole cells, positive up or left
region.kept_before     # lines kept past the top
region.kept_after      # lines kept past the bottom
region.remove          # its cells stay where they are
```

- An *id* above 0 names a region; making another with that id first removes the
  old one.
- `scroll_by` returns a negative count for lines that came in at the near edge.
- With `scrollback: true` rows leaving the top go to the history; the region must
  then be vertical, start at the top left of the main screen and be as wide.
- A region stops scrolling when the terminal resizes or another screen shows.
- Scroll speed (DECSCLM, DECSSCLS) needs no call: a region scrolls as fast as
  you call it.

Back to [Protocols](../protocols.md).
