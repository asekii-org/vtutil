---
title: Pointer shape
description: Change the shape of the mouse pointer over the terminal.
tags: [pointer, mouse, osc-22]
---

# Pointer shape

Programs change the shape of the mouse pointer over the terminal. The calls are
methods of `Terminal`.

| Sequence     | Form                                          | Call                                       |
|--------------|-----------------------------------------------|--------------------------------------------|
| OSC 22 set   | `OSC 22 ; pointer ST`, `OSC 22 ; =pointer ST` | `pointer_shape=`                           |
| OSC 22 push  | `OSC 22 ; >pointer,text ST`                   | `push_pointer_shape`                       |
| OSC 22 pop   | `OSC 22 ; < ST`                               | `pop_pointer_shape`                        |
| OSC 22 query | `OSC 22 ; ?pointer ST`                        | `pointer_shape`, `PointerShape.parse_css?` |

```crystal
term.pointer_shape = :pointer
term.push_pointer_shape(:wait)
term.pop_pointer_shape
term.pointer_shape # => PointerShape::Pointer
term.pointer_shape = nil # the default one
```

- Shapes are `VTUtil::PointerShape`, named as CSS names them (`#css`).
  `Emulator` also takes older X cursor names (`left_ptr`, `hand2`, …).
- The main and the alternate screen have their own shape; the last 16 pushed are
  kept.
- It emits `Event::PointerChanged`; tesserula's `View` sets the pointer. See [The
  host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).

Back to [Protocols](../protocols.md).
