---
title: Text and C0 controls
description: Write text at the cursor, and what the C0 controls do.
tags: [text, control-characters]
---

# Text and C0 controls

Printable text goes in at the cursor with the pen; the C0 controls move the
cursor or invoke character sets. The calls are methods of `Terminal`.

| Sequence        | Form       | Call                                     |
|-----------------|------------|------------------------------------------|
| printable text  | UTF-8      | `write(text)`, `write(char)`             |
| printable ASCII | 0x20-0x7e  | `write_ascii(bytes)`                     |
| REP             | `CSI Pn b` | `repeat(n)`                              |
| BEL             | 0x07       | `bell`                                   |
| BS              | 0x08       | `backspace`                              |
| HT              | 0x09       | `tab`                                    |
| LF, VT, FF      | 0x0a-0x0c  | `index`, then `carriage_return` with LNM |
| CR              | 0x0d       | `carriage_return`                        |
| SO, SI          | 0x0e, 0x0f | `invoke(1)`, `invoke(0)`                 |

```crystal
term.write("hello\n")
term.write('-')
term.repeat(9)                                # nine more '-'
term.write_ascii("from a byte buffer".to_slice)
term.write("a\tb\r\n")
```

- `write` runs the controls of the table itself; other control characters
  and ESC are dropped. Escape sequences are not read.
- `"\n"` returns to the first column too: `Mode::Newline` (LNM) is on by
  default, where in a terminal the PTY adds the return.
  `set_mode(:newline, false)` moves straight down.
- `write_ascii` takes printable ASCII only and skips the checks of `write`:
  the quickest path for text that comes as bytes.
- `repeat` writes the character before the cursor again; nothing when there
  is none. Counts above 65535 stop there.
- ENQ (the answerback) is a reply, not a call.

Back to [Protocols](../protocols.md).
