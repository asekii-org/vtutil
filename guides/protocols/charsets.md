---
title: Character sets
description: Designate and invoke character sets, such as DEC Special Graphics.
tags: [charsets, dec-graphics]
---

# Character sets

Four slots, G0 to G3, hold character sets; the slot invoked into GL maps the
ASCII written next, such as `q` to `─` in DEC Special Graphics. The calls are
methods of `Terminal`.

| Sequence           | Form                                       | Call                                 |
|--------------------|--------------------------------------------|--------------------------------------|
| SCS, 94 characters | `ESC ( F`, `ESC ) F`, `ESC * F`, `ESC + F` | `designate(0..3, set)`               |
| SCS, 96 characters | `ESC - F`, `ESC . F`, `ESC / F`            | `designate(1..3, set)`               |
| SI (LS0), SO (LS1) | 0x0f, 0x0e                                 | `invoke(0)`, `invoke(1)`             |
| LS2, LS3           | `ESC n`, `ESC o`                           | `invoke(2)`, `invoke(3)`             |
| LS1R, LS2R, LS3R   | `ESC ~`, `ESC }`, `ESC \|`                 | `charsets=` with `gr` set            |
| SS2, SS3           | `ESC N`, `ESC O`                           | `single_shift(2)`, `single_shift(3)` |
| DECCIR             | `DCS 1 $ u … ST`                           | `charsets`                           |
| DECRSPS 1          | `DCS 1 $ t … ST`                           | `charsets=`                          |

| *F*       | `Charset`          | *F*               | `Charset`         |
|-----------|--------------------|-------------------|-------------------|
| `B`       | `ASCII`            | `K`               | `German`          |
| `0`       | `DECSpecial`       | `Y`               | `Italian`         |
| `<`, `%5` | `DECSupplemental`  | `E`, `6`, `` ` `` | `NorwegianDanish` |
| `>`       | `DECTechnical`     | `%6`              | `Portuguese`      |
| `A`       | `UK`, 96: `Latin1` | `Z`               | `Spanish`         |
| `4`       | `Dutch`            | `H`, `7`          | `Swedish`         |
| `C`, `5`  | `Finnish`          | `=`               | `Swiss`           |
| `R`, `f`  | `French`           | `Q`, `9`          | `FrenchCanadian`  |

```crystal
term.designate(0, :dec_special)
term.write("lqqk\n")                 # ┌──┐
term.designate(0, :ascii)
term.designate(1, :dec_special)
term.write("\u000Exqx\u000F\n")      # SO, │─│, SI
term.single_shift(2)                 # the next character only, from G2
saved = term.charsets                # a CharsetState
saved[1] = VTUtil::Terminal::Charset::Latin1
term.charsets = saved
```

- A reset terminal holds ASCII in G0 and G1, DEC Supplemental in G2 and G3,
  with G0 in GL and G2 in GR.
- Only characters below 0x80 are mapped. GR is kept for DECCIR alone: UTF-8
  writes nothing through it.
- `write` runs SO and SI itself.
- `charsets` and `charsets=` cover what DECCIR reports and DECRSPS restores
  of the character sets: the designations, `gl`, `gr` and the pending
  `single` shift. The rest of DECCIR is `cursor`, `page`, `pen`,
  `protected?`, `mode?(:origin)` and `wrap_pending?`.
- In `Emulator`, `<` designates the user-preferred supplemental set
  (DECAUPSS), DEC Supplemental by default.
- `save_cursor` keeps the character sets too.

Back to [Protocols](../protocols.md).
