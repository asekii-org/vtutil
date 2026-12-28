---
title: Glyphs
description: Register vector glyphs for characters of your own.
tags: [glyphs, vector-graphics]
---

# Glyphs

The glyph protocol lets a program draw characters of its own: vector glyphs
(`vg`) for the code points of `Terminal::GLYPH_CHARS` (U+100000 to U+1003FF).
Every cell that shows such a character draws its glyph. The calls are methods of
`Terminal`.

| Sequence       | Form                                                                      | Call                                                                |
|----------------|---------------------------------------------------------------------------|---------------------------------------------------------------------|
| register (`r`) | `APC 25a1 ; r ; cp=100000 ; fmt=vg ; vb=0,0,10,10 ; width=2 ; PAYLOAD ST` | `register_glyph(char, Glyph.parse(payload, vb, fit, align, width))` |
| clear (`c`)    | `APC 25a1 ; c ; cp=100000 ST`, all without `cp`                           | `unregister_glyph`, `clear_glyphs`                                  |
| query (`q`)    | `APC 25a1 ; q ; cp=100000 ST`                                             | `glyph?`                                                            |
| support (`s`)  | `APC 25a1 ; s ST`                                                         | (answered by `Emulator`)                                            |

```crystal
square = VTUtil::Terminal::Glyph.parse("fill=nonzero,fg:M0 0L10 0 10 10z", "0,0,10,10")
term.register_glyph('\u{100000}', square)
term.write("\u{100000}")
term.glyph?('\u{100000}') # => true
term.unregister_glyph('\u{100000}')
term.clear_glyphs
```

- `Glyph.parse` raises `VTUtil::Glyphs::Error`; its `reason.code` is the
  reason the protocol replies (`malformed_payload`, `payload_too_large`, …).
- `register_glyph` raises `ArgumentError` for a character outside
  `GLYPH_CHARS`.
- `Glyph.new(view_box:, width:) { |g| g.fill … }` builds the same from Crystal;
  see [Images, glyphs and smooth scrolling](https://github.com/asekii-org/tesserula/blob/main/guides/graphics.md).
- Soft fonts (DECDLD) are not read: register a glyph for each character instead.
- Only the `vg` format is supported, and no graphemes in queries.

Back to [Protocols](../protocols.md).
