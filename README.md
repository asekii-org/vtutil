# vtutil

A terminal without a window for Crystal: the screen model, and an emulator that
reads the escape sequences of xterm, DEC and kitty into it and sends programs
their keyboard, mouse, pastes and reports. It draws nothing and starts no
program; you feed it output and read the cells.

[tesserula](https://github.com/asekii-org/tesserula) draws these terminals on
the GPU, and conchula shows them inside another terminal.

## Installation

```yaml
dependencies:
  vtutil:
    github: asekii-org/vtutil
```

Needs Crystal 1.22. It links no graphics library.

## Usage

| Require            | Gives                                                        |
|--------------------|--------------------------------------------------------------|
| `vtutil`           | everything below                                             |
| `vtutil/vt`        | the same: `Emulator`, `Report`, `FileTransfer`, `Terminal`   |
| `vtutil/vt/report` | `Report` and what it needs                                   |
| `vtutil/term`      | `Terminal`, its events and images, without the emulator      |
| `vtutil/base`      | `Cell`, `Color`, `Key`, `Mods`, `PointerShape` and the like  |

```crystal
require "vtutil"

term = VTUtil::Terminal.new(80, 24)
emulator = VTUtil::Emulator.new(term)

emulator.feed("\e[1mhello\r\n\e[6n")
term.row_text(0)                 # => "hello"
String.new(emulator.take_output) # => "\e[2;1R", for the program
```

## Guides

- [The terminal](guides/terminal.md): text, cursor, editing, screens, history
- [The emulator](guides/vt.md): feeding it, input, captures, what it reads
- [Protocols](guides/protocols.md): each protocol and its methods

## Development

`make help` lists the targets: `make spec` runs the specs, `make check` the
format check, `make docs` the API docs.

## License

[MIT](LICENSE)
