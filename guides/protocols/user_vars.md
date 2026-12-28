---
title: User variables and badge
description: Set named variables and a badge over the terminal, as in iTerm2.
tags: [variables, badge, iterm2, osc-1337]
---

# User variables and badge

iTerm2 lets programs set named variables and a badge over the terminal. The
calls are methods of `Terminal`.

| Sequence                | Form                                                        | Call                        |
|-------------------------|-------------------------------------------------------------|-----------------------------|
| OSC 1337 SetUserVar     | `OSC 1337 ; SetUserVar=NAME=BASE64 ST`, no `=BASE64` unsets | `set_user_var(name, value)` |
| OSC 1337 SetBadgeFormat | `OSC 1337 ; SetBadgeFormat=BASE64 ST`                       | `badge=`                    |
| OSC 1337 ReportVariable | `OSC 1337 ; ReportVariable=BASE64 NAME ST`                  | `user_vars`                 |

```crystal
term.set_user_var("branch", "main")
term.user_vars # => {"branch" => "main"}
term.set_user_var("branch", nil)
term.badge = "\\(user.branch)"
term.badge_text # => "main", the variables filled in
term.variable("session.columns")
```

- `set_user_var` emits `Event::UserVar`, `badge=` emits `Event::Badge` with the
  format as given; see [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).
- Tesserula's `View` draws `badge_text` faint over its top right, across half
  the width and a fifth of the height at most.
- `variable` knows `user.*`, `session.columns`, `session.rows` and
  `session.path`; `Emulator` answers ReportVariable with it.

Back to [Protocols](../protocols.md).
