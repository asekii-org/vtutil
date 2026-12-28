---
title: Inserting and deleting
description: Insert and delete cells, rows and columns at the cursor.
tags: [editing, insert, delete]
---

# Inserting and deleting

These sequences insert or delete cells, rows and columns at the cursor and
move the rest over. The calls are methods of `Terminal`.

| Sequence | Form         | Call                |
|----------|--------------|---------------------|
| ICH      | `CSI Pn @`   | `insert_chars(n)`   |
| DCH      | `CSI Pn P`   | `delete_chars(n)`   |
| ECH      | `CSI Pn X`   | `erase_chars(n)`    |
| IL       | `CSI Pn L`   | `insert_lines(n)`   |
| DL       | `CSI Pn M`   | `delete_lines(n)`   |
| DECIC    | `CSI Pn ' }` | `insert_columns(n)` |
| DECDC    | `CSI Pn ' ~` | `delete_columns(n)` |

```crystal
term.move_to(0, 0)
term.write("abcdef")
term.move_to(2, 0)
term.insert_chars(2)   # "ab  cdef"
term.delete_chars(1)   # "ab cdef"
term.erase_chars(2)    # "ab  def"
term.insert_lines(1)   # a blank row 0, the rest down
```

- `insert_chars` and `delete_chars` move the rest of the row up to the right
  margin; `erase_chars` blanks cells without moving any.
- `insert_lines` and `delete_lines` work inside the scroll region (DECSTBM),
  `insert_columns` and `delete_columns` inside the margins. See
  [Scrolling](scrolling.md).
- Writing that inserts instead of replacing is a mode: `set_mode(:insert,
  true)` (IRM).

Back to [Protocols](../protocols.md).
