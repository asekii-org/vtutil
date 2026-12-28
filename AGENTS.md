# vtutil for agents

A terminal without a window: `VTUtil::Terminal` (screen model) and
`VTUtil::Emulator` (escape sequences in, replies and input out).

## Install and require

```yaml
dependencies:
  vtutil:
    github: asekii-org/vtutil
```

- `require "vtutil"`: all of it. `vtutil/term` leaves out the emulator,
  `vtutil/base` also the terminal.
- `VTUtil::Emulator.new(terminal, options)`: give it the program's output with
  `#feed`. What goes to the program comes from `#take_output`, or to the block
  of `#on_output`.
- `Emulator::Options#name` is what programs see as the terminal's name
  (XTVERSION), `"vtutil"` by default. Pass your own.
- Call a terminal and its emulator from one thread at a time.

## Layout

| Path    | Holds                                                   |
|---------|---------------------------------------------------------|
| `base/` | cells, colors, keys, pointer shapes, text widths        |
| `term/` | `Terminal`: screens, history, selection, images, events |
| `vt/`   | `Emulator`, `Report`, `FileTransfer`, tmux control mode |

`base/` requires neither other directory, `term/` only `base/`, `vt/` only
`term/`.

## Rules

- `Screen`, `PageList` and `Graphics` are internal. Public methods of `Terminal`
  call them and then `touch` (something changed), or `damage` (draw everything
  again); without either, a view shows nothing new.
- What a terminal wants from its host is an event (`term/events.cr`): add it to
  `AnyEvent`, and handle it in tesserula's `View#heard` or `Window#serve`.
- A commented `private def` inside a `record ... do` block breaks `crystal docs`
  (a compiler bug). Reopen the `struct` after the `record` instead.
- New protocol support: method, spec, a guide in `guides/protocols/` and its
  row in `guides/protocols.md`.
- Every guide starts with front matter: `title`, `description` and `tags`.
- The magic `tesserula-vt` of saved terminals stays: saves written before the
  split carry it.

## Rules of `vt/`

- The emulator uses only the public API of `Terminal`. When it falls short,
  extend `Terminal` (method, spec, row in `guides/protocols.md`).
- Modes the terminal has are read and set on it (`mode?`, `set_mode`); the
  emulator keeps only the others. The terminal's `Newline` mode stays off: the
  emulator does LNM itself.
- State of the screen lives in the terminal: pen, title and color stacks, saved
  modes, character sets, smooth regions by id, kitty images and placements by
  id (`image_store`). The emulator keeps only what the wire needs: chunked
  payloads, report strings, id allocation, keyboard flags.
- C0 controls call `index`, `carriage_return`, `tab`, `backspace`; never
  `write` them.
- New sequence: a handler in the topic's file in `vt/emulator/`, an entry in
  the dispatch table or the `case` of `osc.cr`, a spec in `spec/vt/`, and a
  line in `guides/vt.md` when it is a new protocol.
- Replies driven by the host (not by `feed`) call `flush` themselves.
- Reading the clipboard or title, file transfer and opening URLs stay off by
  default (`Emulator::Options`).
- Specs use the `Rig` of `spec/vt/spec_helper.cr`, which answers the methods of
  the emulator and the terminal; it cannot pass blocks.

## Checks

```sh
make spec                # all specs
crystal spec spec/term   # the terminal
crystal spec spec/vt     # the emulator
make check               # formatting
make docs                # API docs
```

- `LZ4_SLOW=1` also runs the exhaustive compression spec.
- `shard.override.yml` (not in git) points dependencies at local checkouts.

The code was split from tesserula, which got the base types, the screen model,
the escape sequence parser and many handlers of `vt/` from termutil; fixes do
not flow between vtutil and termutil by themselves.
