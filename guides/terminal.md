---
title: The terminal
description: Write, move, erase, read and search in a terminal through method calls.
tags: [terminal, text, cursor, search, options]
---

# The terminal

Positions count from 0, *x* before *y*. Negative rows reach into the history
where a method reads text.

## Writing text

```crystal
term.write("plain ")
term.write("red", VTUtil::Terminal::Pen.new(fg: 1))
term.write("\n")
```

`write` handles control characters as a terminal does: `\n`, `\r`, `\t`, `\b`
and `\a`. Escape sequences are not read; ESC is dropped. `\n` also returns to the
first column, unless you turn that off with `term.set_mode(:newline, false)`.

A `Pen` is a color and style. Colors are palette indices (0-255), names,
`#rrggbb` or a `Color`:

```crystal
warning = VTUtil::Terminal::Pen.new(fg: "orange", bold: true, underline: :curly, underline_color: "#ff0000")
term.pen = warning
term.write("from here on ")
term.with_pen(warning.with(bold: false)) { |t| t.write("only this") }
term.pen = VTUtil::Terminal::Pen::DEFAULT
```

`term.colors` changes what the palette shows, for text already there too:

```crystal
term.colors[1] = "#ff5555"
term.colors.background = "navy"
term.colors[VTUtil::Palette::CURSOR] = "#ffcc00"
term.colors.push # ... pop, reset
```

Past the 256 palette colors, `Palette` names the extra ones: `CURSOR`,
`FOREGROUND`, `BACKGROUND`, the selection's, the special colors of bold and the
other styles, and `POINTER_FOREGROUND` and `POINTER_BACKGROUND`. nil takes the
theme's color back.

Links, larger text and protected text:

```crystal
term.link("https://example.org", "docs") { |t| t.write("the docs") }
term.write_sized("Title", scale: 2)
term.protected = true # spared by erases with selective: true
term.protected = false
```

## Many changes at once

`update` shows everything the block does in one frame:

```crystal
term.update do |t|
  t.erase_display(:all)
  t.move_to(0, 0)
  t.write("drawn at once")
end
```

## Cursor

`move_to`, `column=`, `row=`, `cursor_up` and its siblings, `next_line`, `tab`.
`save_cursor` and `restore_cursor` keep place and pen. `cursor_style=` sets the
shape, `cursor_visible=` hides it.

```crystal
term.move_to(10, 2)
term.cursor # => {10, 2}
term.cursor_style = :blinking_bar
term.add_cursor(4, 2) # a further one
```

## Erasing and editing

```crystal
term.erase_line               # to the end; :to_start, :all
term.erase_display(:to_end)
term.insert_lines(2)
term.delete_chars(3)
term.fill_rect('·', VTUtil::Terminal::Rect.new(0, 0, 10, 3))
```

`scroll_out` clears the screen but keeps its text in the history; `clear_history`
drops the history.

Scrolling works inside the margins:

```crystal
term.set_margins(2, 10) # rows 2 to 10
term.scroll_up(3)
term.reset_margins
```

## Screens, pages and status line

```crystal
term.alternate_screen = true # blank, without history
term.alternate_screen = false # back as it was

term.write_status do |line|
  line.carriage_return
  line.erase_line
  line.write(" 3 files changed")
end
```

The status line takes the last row. It is cut when the terminal gets narrower, so
write it again on `Event::Resized`, which also comes when the cells change size
in pixels. `Options#pages` gives a terminal up to six pages, which `go_to_page`
switches.

## Reading

```crystal
term.row_text(0)
term.row_text(-1)  # the newest row of the history; IndexError without one
term.cell(0, 0).fg
term.cell(0, 0, page: 1) # of another page
term.text          # history and screen, wrapped rows joined
term.text({4, -2}, {9, 0}) # from cell 4 of a history row to cell 9 of row 0
term.html          # a <pre> with colors, attributes and links; html(io) writes it
term.size          # columns and rows
```

## Searching

```crystal
term.search("error") # from the bottom up, ignoring case; or a Regex
term.search_next     # the next one up; false: down
matches = term.search_matches
matches.size
matches.index(&.current?) # 0 for the lowest match
term.text(matches[0].from, matches[0].to)
term.clear_search
```

`search_matches` reads the whole history on each call. Keep its result until
something changes, give it a *limit*, or `break` from `each_search_match`.

## Options

```crystal
options = VTUtil::Terminal::Options.new(history: 50_000, pages: 2)
VTUtil::Terminal.new(80, 24, options)
```

`reset` puts everything back, `soft_reset` only modes, margins and pen.
