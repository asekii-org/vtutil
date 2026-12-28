---
title: Contexts
description: Mark which machine, user, container or program output comes from.
tags: [contexts, systemd, osc-3008]
---

# Contexts

A context tells where a part of the output comes from: another machine, user,
container or program, as systemd marks it for terminals. The calls are methods
of `Terminal`.

| Sequence       | Form                                            | Call                                                                      |
|----------------|-------------------------------------------------|---------------------------------------------------------------------------|
| OSC 3008 start | `OSC 3008 ; start=ID ; type=remote ; user=… ST` | `start_context(kind, name:, user:, hostname:, directory:, command_line:)` |
| OSC 3008 end   | `OSC 3008 ; end=ID ; … ST`                      | `end_context(exit_code)`                                                  |

```crystal
term.start_context(:remote, user: "root", hostname: "example.org")
term.write("...")
term.end_context(0)

context = VTUtil::Terminal::Context.new(:container, name: "build")
term.in_context(context) { |t| t.write("inside\n") }

term.contexts              # the open ones, the innermost last
term.scroll_to_context(-1) # the view to the context start above its top
```

- `Context::Kind` follows systemd's types: `Boot`, `Container`,
  `VirtualMachine`, `Elevate`, `ChangePrivileges`, `Subcontext`, `Remote`,
  `Shell`, `Command`, `App`, `Service`, `Session`.
- `start_context` marks the cursor's row and emits `Event::ContextStarted`;
  `end_context` ends the innermost one and emits `Event::ContextEnded`. Your app
  acts on both; see [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).
- `in_context` also ends contexts the block started and left open.
- Tesserula's `View` tints the default background of rows output in a
  `Remote` context blue and in an `Elevate` context red, from the row it
  started on to the last it wrote; the alternate screen all over while one
  runs. Erasing the screen or the history takes the tint off what it erased.
- `Emulator` reads OSC 3008 and ends only the contexts its program started.

Back to [Protocols](../protocols.md).
