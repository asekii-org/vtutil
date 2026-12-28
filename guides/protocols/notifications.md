---
title: Notifications
description: Show desktop notifications from a program.
tags: [notifications, osc-9, osc-99, osc-777]
---

# Notifications

Programs show desktop notifications. The call is a method of `Terminal`.

| Sequence       | Form                                              | Call                                                 |
|----------------|---------------------------------------------------|------------------------------------------------------|
| OSC 9 (iTerm2) | `OSC 9 ; BODY ST`                                 | `notify("", body)`                                   |
| OSC 777        | `OSC 777 ; notify ; TITLE ; BODY ST`              | `notify(title, body)`                                |
| OSC 99 (kitty) | `OSC 99 ; i=ID:p=title:u=2:o=unfocused ; TEXT ST` | `notify(title, body, id:, urgency:, occasion:, ...)` |

```crystal
note = term.notify("Build failed", "3 errors", id: "build", urgency: :critical,
  occasion: :unfocused, buttons: ["Show", "Retry"], timeout: 10.seconds)
note.on_activate { |button| puts button ? note.buttons[button] : "the notification" }
note.on_close { puts "gone" }
note.close
```

- *id* replaces the last notification of that id.
- OSC 99 `u` is 0 `Low`, 1 `Normal`, 2 `Critical`; `o` is `always`,
  `unfocused` or `invisible` (`Occasion::Hidden`). `Emulator` reads all of
  kitty's keys and parts:

  | Key or part      | Becomes                                                                                                                                         |
  |------------------|-------------------------------------------------------------------------------------------------------------------------------------------------|
  | `n`, `N`         | *icon*, *app_icon*: the first name; `error`, `warn`, `info`, `question`, `help`, `file-manager`, `system-monitor`, `text-editor` as theme icons |
  | `p=icon`, `g`    | *image*, decoded with `Image.decode?`; kept by its `g` for later notifications (32 at most)                                                     |
  | `p=buttons`      | *buttons*, split at U+2028                                                                                                                      |
  | `s`              | *sound*: `system` is nil, `silent` none, `error`, `warn`, `info`, `question` theme sounds                                                       |
  | `w`              | *timeout*: -1 nil, 0 zero (until closed), else milliseconds                                                                                     |
  | `f`, `t`         | *app_name*, *types*                                                                                                                             |
  | `a`              | `report` answers clicks: `OSC 99 ; i=ID ; [BUTTON] ST`, buttons from 1; `focus` (the default) is *focus*                                        |
  | `c=1`            | answers the close: `OSC 99 ; i=ID:p=close ; ST`, not for one replaced by its id                                                                 |
  | `p=close`        | closes the notification of that id                                                                                                              |
  | `p=alive`, `p=?` | answer with the ids still shown, and with what is supported                                                                                     |

  Parts sent in chunks (`d=0`) are joined, base64 too. Ids lose the characters
  kitty does not allow; answers without one carry `i=0`. Icon names are not
  looked up: the first is used.
- OSC 9 with a number first is a ConEmu command, not a notification: see
  [Program status](program_status.md) and [Working
  directory](working_directory.md).
- `notify` emits `Event::Notification`; `Window#serve` shows it with
  `notify-send` unless you pass `notifications: false`. A host of your own calls
  `Notification#activated` and `#closed!`. See [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).

Back to [Protocols](../protocols.md).
