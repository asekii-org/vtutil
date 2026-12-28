---
title: Working directory
description: Tell the terminal which directory the shell is in.
tags: [directory, shell, osc-7]
---

# Working directory

Shells tell the terminal the directory they are in. The call is a method of
`Terminal`.

| Sequence            | Form                                                            | Call                 |
|---------------------|-----------------------------------------------------------------|----------------------|
| OSC 7               | `OSC 7 ; file://HOST/PATH ST`, or `kitty-shell-cwd://HOST/PATH` | `working_directory=` |
| OSC 9 ; 9 (ConEmu)  | `OSC 9 ; 9 ; PATH ST`                                           | `working_directory=` |
| OSC 633 P (VS Code) | `OSC 633 ; P ; Cwd=PATH ST`                                     | `working_directory=` |
| OSC 1337 CurrentDir | `OSC 1337 ; CurrentDir=PATH ST`                                 | `working_directory=` |

```crystal
term.working_directory = "/home/me/src"            # an absolute path
term.working_directory = "file://box/home/me/src"  # or a file:// URI
term.working_directory                            # => "file://box/home/me/src"
```

- A path becomes a `file://` URI with the local host name.
- It emits `Event::WorkingDirectory` with the URI, host and path. Your app acts
  on it; see [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).
- It raises `ArgumentError` for anything but an absolute path or a `file://`
  URI.

Back to [Protocols](../protocols.md).
