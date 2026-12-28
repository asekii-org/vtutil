---
title: Colors
description: Change the palette and the extra colors, such as foreground, background and cursor.
tags: [colors, palette, osc-4]
---

# Colors

Programs change the colors a terminal shows: the 256 palette colors and the
extra colors (default foreground and background, cursor, selection, mouse
pointer and attribute colors). `Terminal#colors` holds them.

| Sequence                | Form                         | Call                                                                          |
|-------------------------|------------------------------|-------------------------------------------------------------------------------|
| OSC 4                   | `OSC 4 ; n ; spec ST`        | `colors[n] = spec`                                                            |
| OSC 5                   | `OSC 5 ; n ; spec ST`        | `colors[Palette::SPECIAL_BOLD + n] = spec`                                    |
| OSC 10, 11              | `OSC 10 ; spec ST`           | `colors.foreground =`, `colors.background =`                                  |
| OSC 12                  | `OSC 12 ; spec ST`           | `colors.cursor =`                                                             |
| OSC 13, 14              | `OSC 13 ; spec ST`           | `colors.pointer_foreground =`, `colors.pointer_background =`                  |
| OSC 17, 19              | `OSC 17 ; spec ST`           | `colors.selection_background =`, `colors.selection_foreground =`              |
| OSC 21                  | `OSC 21 ; key = spec ; … ST` | `colors[index] =`; `nil` for a bare `key`, `colors.dynamic(index)` for `key=` |
| OSC 104, 105            | `OSC 104 ; n ST`             | `colors[n] = nil`, all without *n*                                            |
| OSC 110-114, 117, 119   | `OSC 110 ST`                 | `colors[index] = nil`                                                         |
| XTPUSHCOLORS, OSC 30001 | `CSI Ps # P`                 | `colors.push`, `colors.push(slot)`                                            |
| XTPOPCOLORS, OSC 30101  | `CSI Ps # Q`                 | `colors.pop`, `colors.pop(slot)`                                              |
| XTREPORTCOLORS          | `CSI # R`                    | `colors.saved_top`, `colors.saved_count`                                      |

A `spec` with `?` asks for the color, read with `colors[index]`.

```crystal
term.colors[1] = "#ff5555"
term.colors.background = "navy"
term.colors[VTUtil::Palette::CURSOR] = "orange"
term.colors[VTUtil::Palette::SELECTION_BACKGROUND] = 4 # what palette color 4 shows
term.colors[VTUtil::Palette::CURSOR] # => {255, 165, 0}
term.colors.bold = "#ffffff"            # OSC 5 0
term.colors[1] = nil                    # the theme's again
term.colors.visual_bell = "red"         # OSC 21 visual_bell
term.colors.dynamic(VTUtil::Palette::CURSOR) # the color of the text under it

term.colors.push # slot 1
term.colors.push # slot 2
term.colors.saved_count # => 2
term.colors.pop  # slot 2
term.colors.reset
```

- Indices 0-255 are the palette. The extra colors are `Palette::CURSOR` (256)
  to `Palette::VISUAL_BELL` (270), as `UInt32`. An `Int32` index sets
  only the palette.
- A color is a `Color`, a name, `#rrggbb`, a `Palette::RGB`, or a palette index
  standing for the color it shows now. `nil` brings back the theme's color.
- `dynamic` lets the cursor, its text, the selection and the visual bell take
  their colors from the text: OSC 21 answers `key=` for them, and for selection
  and bell colors never set.
- OSC 21 answers kitty's own read-only keys (`url_color`, scrollbar and tab bar
  colors) and `transparent_background_color1` to `7` as unknown.
- Text already written changes along with its color. Every change emits
  `Event::ColorsChanged`.
- `push` saves the changed colors in slots 1 to 10 (`Colors::MAX_SAVED`). By
  default it uses the slot above `saved_top`, and `pop` takes back that top
  slot.
- `reset` brings back every color of the theme. Tesserula's `View` sets the theme's
  colors.

Back to [Protocols](../protocols.md).
