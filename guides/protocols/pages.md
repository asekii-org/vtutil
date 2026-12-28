---
title: Pages and status line
description: Use up to six pages of text and a status line under the screen.
tags: [pages, status-line]
---

# Pages and status line

A terminal can have up to six pages of text, and a status line under the
screen. The calls are methods of `Terminal`.

| Sequence | Form          | Call                                                 |
|----------|---------------|------------------------------------------------------|
| NP       | `CSI Ps U`    | `go_to_page(page + n, home: true)`                   |
| PP       | `CSI Ps V`    | `go_to_page(page - n, home: true)`                   |
| PPA      | `CSI Ps SP P` | `go_to_page(n - 1)`                                  |
| PPR      | `CSI Ps SP Q` | `go_to_page(page + n)`                               |
| PPB      | `CSI Ps SP R` | `go_to_page(page - n)`                               |
| DECPCCM  | `CSI ? 64 h`  | `set_mode(:page_coupling, true)`                     |
| DECSSDT  | `CSI Ps $ ~`  | `status_line = :none`, `:indicator`, `:writable`     |
| DECSASD  | `CSI Ps $ }`  | `on_status_line = true`, `false`; `write_status { }` |

```crystal
term = VTUtil::Terminal.new(80, 24, VTUtil::Terminal::Options.new(pages: 2))
term.go_to_page(1, home: true)
term.write("on page 1")
term.go_to_page(0)
term.cell(0, 0, page: 1).to_s # => "o"
term.show_page(1)             # shown, the cursor stays on page 0
term.page                     # => 0
term.shown_page               # => 1

term.write_status do |line|
  line.carriage_return
  line.erase_line
  line.write(" 3 files changed")
end
```

- `Options#pages` sets the number of pages, from 1 to 6. Pages count from 0,
  where the sequences count from 1.
- The page that shows follows the cursor while `Mode::PageCoupling` is set,
  which it is at power-on. `show_page` shows a page without moving the cursor
  to it.
- `go_to_page` does nothing on the alternate screen or the status line, and
  `cell(page:)` reads the screen in use there instead.
- A writable status line takes the screen's last row. `write_status` makes the
  line writable, writes in the block and returns to the screen. A narrower
  terminal cuts the status line, so write it again on `Event::Resized`.
- `Indicator` takes no row: the host can show a status line of its own.

Back to [Protocols](../protocols.md).
