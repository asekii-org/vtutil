---
title: Window and bell
description: Ask the host to change its window, ring the bell or light the keyboard LEDs.
tags: [window, bell, leds]
---

# Window and bell

Programs ask the host to iconify, raise, resize or flash its window, to ring
the bell or to light the keyboard LEDs. The calls are methods of `Terminal`.
Each emits an event that the host acts on.

| Sequence                    | Form                                 | Call                                                                                     | Event              |
|-----------------------------|--------------------------------------|------------------------------------------------------------------------------------------|--------------------|
| XTWINOPS 1, 2, 5, 6, 7      | `CSI Ps t`                           | `window_action(:deiconify)`, `:iconify`, `:raise`, `:lower`, `:refresh`                  | `WindowOp`         |
| XTWINOPS 9                  | `CSI 9 ; Ps t`                       | `window_action(:restore)`, `:maximize`, `:maximize_vertically`, `:maximize_horizontally` | `WindowOp`         |
| XTWINOPS 10                 | `CSI 10 ; Ps t`                      | `window_action(:fullscreen_off)`, `:fullscreen_on`, `:fullscreen_toggle`                 | `WindowOp`         |
| XTWINOPS 3                  | `CSI 3 ; x ; y t`                    | `move_window(x, y)`                                                                      | `WindowMove`       |
| XTWINOPS 4, 8               | `CSI 8 ; rows ; cols t`              | `request_size(cols, rows)`                                                               | `SizeRequest`      |
| DECSLPP (XTWINOPS 24+)      | `CSI Ps t`                           | `request_size(rows: n)`                                                                  | `SizeRequest`      |
| DECSCPP, DECCOLM            | `CSI Ps $ \|`, `CSI ? 3 h`           | `request_size(cols: 80 or 132)`                                                          | `SizeRequest`      |
| DECSNLS                     | `CSI Ps * \|`                        | `request_size(rows: n)`                                                                  | `SizeRequest`      |
| OSC 1337 `StealFocus`       | `OSC 1337 ; StealFocus ST`           | `window_action(:focus)`                                                                  | `WindowOp`         |
| OSC 1337 `RequestAttention` | `OSC 1337 ; RequestAttention=yes ST` | `request_attention(:yes)`, `:no`, `:once`, `:fireworks`                                  | `AttentionRequest` |
| BEL                         | `BEL`                                | `bell`                                                                                   | `Bell`             |
| DECSWBV, DECSMBV            | `CSI Ps SP t`, `CSI Ps SP u`         | `bell_volume=`, `margin_bell_volume=`                                                    | —                  |
| DECLL                       | `CSI Ps q`                           | `leds = Leds::CapsLock`                                                                  | `LedsChanged`      |

```crystal
term.on(VTUtil::Terminal::Event::Bell) { puts "ding" }
term.window_action(:fullscreen_on)
term.request_size(cols: 132)
term.request_attention(:once)
term.bell_volume = :low
term.leds = VTUtil::Terminal::Leds::CapsLock | VTUtil::Terminal::Leds::NumLock
term.bell
```

- `Window#serve` acts on the window actions, attention and size requests.
  Iconify minimizes the window. Deiconify, raise and focus ask for attention.
  Refresh redraws. Lower does nothing, since Wayland has no way to lower a
  window.
- Tesserula's `View` flashes on `Event::Bell` while `visual_bell` is on.
- Moving the window, the LEDs, the bell volumes and the icon title are left to
  your app. Wayland does not let a program move its window or light the LEDs.
- `request_size` takes cells. `nil` keeps that size. The compositor decides
  whether the window changes size.
- `bell_volume` and `margin_bell_volume` are `BellVolume::Off`, `Low` or
  `High`. They only hold the value: the host rings the bell.

Back to [Protocols](../protocols.md).
