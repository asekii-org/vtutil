---
title: Hyperlinks
description: Make text clickable.
tags: [hyperlinks, osc-8]
---

# Hyperlinks

A hyperlink makes the text written while it is on clickable. The calls are
methods of `Terminal`.

| Sequence | Form                                  | Call                                       |
|----------|---------------------------------------|--------------------------------------------|
| OSC 8    | `OSC 8 ; id=ID ; URI ST`              | `link=` with a `Link`, `link(uri, id) { }` |
| OSC 8    | `OSC 8 ; ; ST` (empty URI)            | `link = nil`                               |
| OSC 5525 | `OSC 5525 ; i=ID : s=SERIAL ; URL ST` | `View#open_link(url)` of tesserula         |

```crystal
term.link("https://example.org", "docs") { |t| t.write("the docs") }

term.link = "https://example.org/a" # from here on
term.write("a link")
term.link = nil                      # ends it

term.link = VTUtil::Link.new("x1", "https://example.org/b")
term.write("one link")
term.link = nil
term.link # => nil
```

- Cells with the same id and URI are one link, also where other text lies
  between them.
- tesserula's `View#on_link` hears the link the user clicks with the left button; with
  a handler the view underlines the link under the pointer.
  `Window#serve` opens it unless you pass `links: false`; see
  [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).
- Parameters other than `id=` are dropped.
- OSC 5525 asks to open a URL as if the user clicked a link to it. Checking
  the request (serial of a recent key or click, focus) is the bridge's;
  `View#open_link` then calls the `on_link` handlers and returns `false` when
  there are none.

Back to [Protocols](../protocols.md).
