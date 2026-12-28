---
title: App id
description: Let a program name itself to the desktop.
tags: [app-id, desktop, osc-176]
---

# App id

A program names itself to the desktop, which matches the window to a `.desktop`
file and groups it with that program's windows. The call is a method of
`Terminal`.

| Sequence | Form              | Call          |
|----------|-------------------|---------------|
| OSC 176  | `OSC 176 ; id ST` | `app_id = id` |

```crystal
term.on(VTUtil::Terminal::Event::AppId) { |ev| puts ev.id }
term.app_id = "org.example.editor"
term.app_id = "" # the host's own again
```

- `app_id=` emits `Event::AppId`. `Window#serve` gives the id to the window, and
  the window's own back for "". Notifications go by it too.
- `reset` gives back the host's own.

Back to [Protocols](../protocols.md).
