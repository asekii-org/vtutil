---
title: Erasing
description: Blank part of a row or the screen, clear the history, and protect text from erases.
tags: [erasing, history]
---

# Erasing

These sequences blank part of the row or the screen, clear the history, and
protect text from selective erases. The calls are methods of `Terminal`.

| Sequence | Form         | Call                                   |
|----------|--------------|----------------------------------------|
| EL       | `CSI Ps K`   | `erase_line(what)`                     |
| ED       | `CSI Ps J`   | `erase_display(what)`                  |
| ED 3     | `CSI 3 J`    | `clear_history`                        |
| ED 22    | `CSI 22 J`   | `scroll_out`                           |
| DECSEL   | `CSI ? Ps K` | `erase_line(what, selective: true)`    |
| DECSED   | `CSI ? Ps J` | `erase_display(what, selective: true)` |
| DECSCA   | `CSI Ps " q` | `protected=`                           |

*Ps* 0, 1 and 2 are the `Erase` values `:to_end`, `:to_start` and `:all`; the
cursor's cell is erased in the first two. DECSCA 1 is `protected = true`, 0
and 2 `false`.

```crystal
term.erase_line                   # to the end of the row
term.erase_line(:to_start)
term.protected = true
term.write("kept")
term.protected = false
term.erase_display(:all, selective: true) # "kept" stays
term.scroll_out                   # clear, the text into the history
term.clear_history
```

- `erase_display(:all)` also removes the images on the screen.
- `scroll_out` moves the screen's text into the history before erasing:
  clearing without losing what was shown.
- `clear_history` removes the history with its images.
- Selective erases spare only protected text; the other erases blank it too.
- ECH is in [Inserting and deleting](editing.md), DECERA and DECSERA in
  [Rectangles](rectangles.md).

Back to [Protocols](../protocols.md).
