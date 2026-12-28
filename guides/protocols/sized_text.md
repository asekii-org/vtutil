---
title: Sized text
description: Draw text larger than a cell, or smaller inside its cells.
tags: [text, size, kitty, osc-66]
---

# Sized text

Kitty's text sizing draws text larger than a cell, or a smaller font inside its
cells. The call is a method of `Terminal`.

| Sequence | Form                                         | Call          |
|----------|----------------------------------------------|---------------|
| OSC 66   | `OSC 66 ; s=2:w=0:n=1:d=2:v=0:h=0 ; TEXT ST` | `write_sized` |

| Key                | Argument             | Meaning                                               |
|--------------------|----------------------|-------------------------------------------------------|
| `s`                | `scale:`             | rows of the block and times the size, 1-7             |
| `w`                | `width:`             | width in cells at scale 1; 0 the text's own, else 1-7 |
| `n`, `d`           | `fraction:`          | `{n, d}`, both 0-15, n below d: a smaller font inside |
| `v`, `h`           | `valign:`, `halign:` | `Align::Start`, `End`, `Center` (0, 1, 2)             |
| `x`, `y`, `c`, `r` | `part:`              | `{x, y, c, r}`: only that rectangle of the block      |

```crystal
term.write_sized("Title", scale: 2)
term.write_sized("½", width: 1, fraction: {1, 2}, valign: :center, halign: :center)
term.write_sized("A", scale: 2, width: 1, part: {0, 1, 2, 1}) # the bottom half
```

- The cursor moves past the block; at the right margin it wraps first.
- A part (`part:`, OSC 66 `x`, `y`, `c`, `r`) needs a width and must lie inside
  the block, else nothing is drawn; `c` and `r` of 0 reach the block's edge. It
  is drawn at the cursor, which moves `c` cells right, and erases the
  characters it covers, unless it is the same part of the same character drawn
  again. Parts next to each other as in their block show the whole character,
  whose text `text` and `html` give once.
- `Emulator` drops text over 4096 bytes in one sequence.

Back to [Protocols](../protocols.md).
