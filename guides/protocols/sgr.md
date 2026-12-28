---
title: Pen (SGR)
description: Set the colors and attributes of the text written next.
tags: [sgr, pen, colors, attributes]
---

# Pen (SGR)

SGR sets the colors and attributes of the text written next; here that is a
`Terminal::Pen`. XTPUSHSGR and XTPOPSGR keep pens on a stack. The calls are
methods of `Terminal`.

| Sequence  | Form                      | Call                          |
|-----------|---------------------------|-------------------------------|
| SGR       | `CSI Pm m`                | `pen=`, `with_pen`            |
| XTPUSHSGR | `CSI Pm # {` (also `# p`) | `push_pen`, `push_pen(parts)` |
| XTPOPSGR  | `CSI # }` (also `# q`)    | `pop_pen`                     |

| SGR parameter        | `Pen.new` / `Pen#with` argument                                     |
|----------------------|---------------------------------------------------------------------|
| 0                    | `Pen::DEFAULT`                                                      |
| 1, 2, 3              | `bold:`, `faint:`, `italic:`                                        |
| 4, 4:0-5, 21         | `underline:` (`:single`, `:double`, `:curly`, `:dotted`, `:dashed`) |
| 5, 6                 | `blink:`                                                            |
| 7, 8, 9              | `reverse:`, `invisible:`, `struck:`                                 |
| 53, 55               | `overline:`                                                         |
| 22-25, 27-29         | the same arguments `false` (22: bold and faint)                     |
| 30-37, 90-97, 38;5;n | `fg: 0..255`                                                        |
| 38;2;r;g;b           | `fg: "#rrggbb"` or `Color.rgb(r, g, b)`                             |
| 39                   | `fg: Color::FOREGROUND`                                             |
| 40-49, 100-107       | `bg:`, likewise                                                     |
| 58, 59               | `underline_color:`, nil                                             |

```crystal
term.pen = VTUtil::Terminal::Pen.new(fg: 1, bold: true)
term.pen = term.pen.with(underline: :curly, underline_color: "#ff8800")
term.push_pen(:foreground)          # XTPUSHSGR 30
term.pen = term.pen.with(fg: "green")
term.write("green")
term.pop_pen                        # red again, still curly
term.with_pen(term.pen.with(bold: false)) { |t| t.write("once") }
term.pen = VTUtil::Terminal::Pen::DEFAULT
```

- Colors are palette indices (0-255), which follow `colors`, names, `#rrggbb`
  or a `Color`.
- `push_pen` keeps at most 10 pens; further pushes are dropped. `pop_pen` on
  an empty stack does nothing.
- `push_pen(parts)` saves only those `PenParts`, and `pop_pen` then takes
  back only them. XTPUSHSGR's parameters name them: 1 2 3 4 5 7 8 9 21, 30
  the foreground, 31 the background; 4 and 21 the underline with its color.
  `PenParts::Overline` has no parameter.
- `with_pen` and `write(text, pen)` put the pen back after.

Back to [Protocols](../protocols.md).
