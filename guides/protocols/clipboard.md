---
title: Clipboard
description: Copy and read text and other data through the clipboard.
tags: [clipboard, osc-52, osc-5522]
---

# Clipboard

Programs put text and other data on the clipboard and read it back. The calls
are methods of `Terminal`.

| Sequence                 | Form                                                       | Call                                |
|--------------------------|------------------------------------------------------------|-------------------------------------|
| OSC 52 set               | `OSC 52 ; c ; BASE64 ST` (`c`, `p`, `s`)                   | `copy(text, target)`                |
| OSC 52 read              | `OSC 52 ; c ; ? ST`                                        | `read_clipboard(mime, target) { }`  |
| OSC 5522 write           | `OSC 5522 ; type=write ST`, then `wdata`, `walias`         | `copy(hash, target)`                |
| OSC 5522 read            | `OSC 5522 ; type=read ; BASE64 MIME TYPES ST`              | `read_clipboard`, `clipboard_types` |
| OSC 1337 CopyToClipboard | `OSC 1337 ; CopyToClipboard= ST` … `OSC 1337 ; EndCopy ST` | `copy(text)`                        |

Targets are `ClipboardTarget::Clipboard`, `Primary` and `Selection` (`c`, `p`,
`s`); OSC 5522 knows the first two (`loc=primary`).

```crystal
term.copy("text")
term.copy("selected", :primary)
term.copy({"text/html" => "<b>42</b>", "text/plain" => "42"})

term.clipboard_types { |types| p types }
term.read_clipboard("image/png") do |png|
  p png.try(&.size) # nil when the clipboard has none
end
```

- Each call emits an event: `Event::Clipboard`, `Event::ClipboardRead` and
  `Event::ClipboardTypes`, the last two with a `reply` proc. Tesserula's `View` acts on
  them with the surface's clipboard; see [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md). A host that
  cannot read the clipboard at all calls `ClipboardRead#unavailable`, which
  `Emulator` answers with `ENOSYS`.
- `copy(image)` puts an `Image`'s frame on the clipboard as PNG.
- `Emulator` answers reads with its `Options#read_clipboard`, or, for OSC
  5522, the password of a paste event (mode 5522). Other reads go to
  `on_clipboard_ask`, refused without it; `allow(always: true)` lets later
  reads with the same `name` and `pw` through until a reset:

```crystal
emulator.on_clipboard_ask do |ask|
  ask.name == "vim" ? ask.allow(always: true) : ask.deny
end
```

Back to [Protocols](../protocols.md).
