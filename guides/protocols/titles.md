---
title: Titles
description: Set the window and icon titles, and keep them on a stack.
tags: [titles, window]
---

# Titles

Programs set the window title and the icon title, and keep them on a stack
while they run. The calls are methods of `Terminal`.

| Sequence        | Form                   | Call                                                                          |
|-----------------|------------------------|-------------------------------------------------------------------------------|
| OSC 0           | `OSC 0 ; text ST`      | `title = text`, `icon_title = text`                                           |
| OSC 1           | `OSC 1 ; text ST`      | `icon_title = text`                                                           |
| OSC 2           | `OSC 2 ; text ST`      | `title = text`                                                                |
| XTWINOPS 22     | `CSI 22 ; Ps t`        | `push_title`; *Ps* 1 `icon: true, title: false`, 2 `title: true, icon: false` |
| XTWINOPS 23     | `CSI 23 ; Ps t`        | `pop_title`, the same                                                         |
| XTWINOPS 20, 21 | `CSI 20 t`, `CSI 21 t` | read `icon_title`, `title`                                                    |

```crystal
term.on(VTUtil::Terminal::Event::Title) { |ev| puts ev.text }
term.title = "build"
term.push_title
term.title = "tests"
term.pop_title # "build" again
term.push_title(icon: false) # only the title
term.pop_title(title: true, icon: false)
```

- `title=` emits `Event::Title`, and `icon_title=` emits `Event::IconTitle`.
  `Window#serve` puts the title on the window. The icon title is left to your
  app.
- The stack holds the last 10 entries. `pop_title` on an empty stack does
  nothing, and it restores only what the entry saved and the arguments ask
  for.
- Hex and Latin-1 titles (XTSMTITLE, XTRMTITLE) are decoded by `Emulator`.
  Here titles are `String`s.

Back to [Protocols](../protocols.md).
