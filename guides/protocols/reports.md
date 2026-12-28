---
title: Reports
description: Find what the terminal answers when a program asks about its state.
tags: [reports, queries]
---

# Reports

A program asks the terminal about its state, and the terminal answers on the
program's input. The answers are bytes for a program, so `Terminal` has no
call for them. Its getters hold everything an answer needs.

| Sequence                     | Form                         | Read from                                                                                                                              |
|------------------------------|------------------------------|----------------------------------------------------------------------------------------------------------------------------------------|
| DSR 6, DECXCPR               | `CSI 6 n`, `CSI ? 6 n`       | `cursor`, `page`, `margins`, `side_margins`, `mode?(:origin)`                                                                          |
| DECRQM                       | `CSI Ps $ p`, `CSI ? Ps $ p` | `mode?`, `alternate_screen?`                                                                                                           |
| DECRQSS                      | `DCS $ q Pt ST`              | `pen`, `margins`, `side_margins`, `protected?`, `cursor_style`, `cols`, `rows`, `on_status_line?`, `status_line`, `stream_attributes?` |
| DECRQPSR 1 (DECCIR)          | `CSI 1 $ w`                  | `cursor`, `page`, `pen`, `protected?`, `mode?(:origin)`, `charsets`, `wrap_pending?`                                                   |
| DECRQPSR 2 (DECTABSR)        | `CSI 2 $ w`                  | `tab_stops`                                                                                                                            |
| DECRSPS                      | `DCS Ps $ t Pt ST`           | `move_to`, `go_to_page`, `pen=`, `protected=`, `charsets=`, `wrap_pending=`, `tab_stops=`                                              |
| DECRQTSR 2                   | `CSI 2 ; Pu $ u`             | `colors[0]` to `colors[15]`                                                                                                            |
| DECRQDE                      | `CSI " v`                    | `rows`, `cols`, `page`                                                                                                                 |
| XTWINOPS 14, 16, 18          | `CSI Ps t`                   | `cell_pixels`, `cols`, `rows`                                                                                                          |
| XTWINOPS 20, 21              | `CSI Ps t`                   | `icon_title`, `title`                                                                                                                  |
| XTGETTCAP                    | `DCS + q Pt ST`              | `cols`, `rows`                                                                                                                         |
| XTREPORTCOLORS               | `CSI # R`                    | `colors.saved_top`, `colors.saved_count`                                                                                               |
| OSC 4, 5, 10-19, 21 with `?` | `OSC Ps ; ? ST`              | `colors[index]`                                                                                                                        |
| kitty multiple cursors 100   | `CSI > 100 SP q`             | the extra cursors                                                                                                                      |

```crystal
term.move_to(4, 2)
term.cursor        # => {4, 2}
term.mode?(:origin)
term.wrap_pending? # => false
term.tab_stops     # => [8, 16, …]
term.charsets
term.history_limit
term.colors[VTUtil::Palette::BACKGROUND]
```

- The getters count from 0, while the replies count from 1.
- DA1, DA2, DA3, XTVERSION and the fixed DEC status reports (printer,
  keyboard, locator and the like) depend on the emulator, not on the screen.
  `Emulator` answers them by itself.
- `history_limit` tells a program whether history and smooth scrolling are
  available (OSC 2254).
- The restoring sequences (DECRSPS, a cursor report played back) are sets, not
  reads. `wrap_pending=` exists for them.

Back to [Protocols](../protocols.md).
