---
title: Images
description: Place images sent as kitty graphics, sixel or iTerm2 files.
tags: [images, kitty, sixel, iterm2]
---

# Images

Kitty graphics, sixel and iTerm2's inline files all end in an `Image` placed on
the screen. The calls are methods of `Terminal` unless said otherwise.

| Sequence                              | Form                                         | Call                                                       |
|---------------------------------------|----------------------------------------------|------------------------------------------------------------|
| kitty graphics, transmit (`a=t`)      | `APC G a=t,i=ID,f=100 ; BASE64 ST`           | `image_store.store(id, image, number)`                     |
| kitty graphics, put (`a=p`, `a=T`)    | `APC G a=p,i=ID,p=PID,c=COLS,r=ROWS ST`      | `image_store.place(id, pid, cols:, rows:, …)`              |
| kitty, relative placement (`P`, `Q`)  | `APC G a=p,i=ID,P=PARENT,Q=PPID,H=X,V=Y ST`  | `image_store.place(…, relative_to: placement, at: {x, y})` |
| kitty, virtual placement (`U=1`)      | `APC G a=p,U=1,i=ID,c=COLS,r=ROWS ST`        | `image_store.place_virtual`                                |
| kitty, Unicode placeholders           | U+10EEEE with diacritics                     | `virtual?(id, pid).inline`, `write_image`                  |
| kitty, delete (`a=d`)                 | `APC G a=d,d=i,i=ID ST`                      | `image_store.remove { }`, `release`, `delete`, `clear`     |
| kitty, frames (`a=f`, `a=c`)          | `APC G a=f,i=ID,… ; BASE64 ST`               | `Image#add_frame`, `#draw`, `#copy`, `#set_gap`            |
| kitty, animation (`a=a`)              | `APC G a=a,i=ID,s=3,v=LOOPS ST`              | `Image#play`, `#stop`, `#show`, `#loops=`                  |
| kitty, indexed colors (`f=8`, `f=16`) | `APC G a=T,f=16,s=W,v=H ; BASE64 ST`         | `Image.indexed(w, h, indexes, alpha:)`                     |
| kitty, read (`a=r`)                   | `APC G a=r,i=ID ; TOKEN ST`                  | `Emulator#give_read_token`                                 |
| sixel                                 | `DCS P1 ; P2 ; P3 q DATA ST`                 | `place_image(image, cursor: …)`                            |
| OSC 1337 File                         | `OSC 1337 ; File=inline=1;width=…:BASE64 ST` | `place_image(image, cols:, rows:, contain:)`               |

```crystal
pixels = Bytes.new(16 * 16 * 4, 255_u8) # straight RGBA, rows from the top
image = VTUtil::Terminal::Image.new(16, 16, pixels)

placed = term.place_image(image, cols: 4, at: {0, 0})
placed.cell # => {0, 0}; the row is negative once in the history
term.place_image(image, cols: 2, relative_to: placed, at: {1, 1}, z: 1)

icon = term.inline_image(image, cols: 2, rows: 1)
term.write_image(icon) # cells that move, scroll and erase like text

image.add_frame(pixels, 100)
image.loops = 3 # without starting it
image.play(image.loops)
```

## By id

`image_store` keeps images under the ids and numbers kitty graphics names them
by, and placements under placement ids:

```crystal
store = term.image_store
store.store(1, image, 7)        # id 1, number 7
store.id_for_number?(7)         # => 1
placement = store.place(1, 2, cols: 4)
store.placement?(1, 2)          # => placement
store.name_of?(placement)       # => {1, 2}

virtual = store.place_virtual(1, 3, 4, 2, {0, 0, 16, 16})
term.write_image(virtual.inline, rows: 0..0, cols: 1..1) # one placeholder cell

store.remove { |id, pid| pid == 2 } # => [1], the images they showed
store.release(1)                    # forgets it once nothing shows it
store.delete(1)                     # forgets it and removes what shows it
store.clear
```

- An indexed image holds palette indices; a terminal draws it in its colors when
  it places it and again when they change. It has no animation.
- The read action answers only a program given a token with
  `give_read_token`: the token reads every image of the terminal.
- Placing again with the same nonzero placement id moves the placement.
  Storing another image under an id removes everything that showed the old one.
- `virtual?(id, 0)` returns the image's first virtual placement.

## Notes

- Kitty chunks (`m=1`), media and compression belong to the byte stream:
  `Emulator` gathers them, you hold the whole `Image`. The store keeps no
  quota.
- Sixel registers and XTSMGRAPHICS are `Emulator`'s; the terminal sees the
  decoded image.
- ReGIS and Tektronix drawing are not read: draw the picture and `place_image`
  it.
- More on placing, layers and playing: [Images, glyphs and smooth
  scrolling](https://github.com/asekii-org/tesserula/blob/main/guides/graphics.md).

Back to [Protocols](../protocols.md).
