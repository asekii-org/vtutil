---
title: Shell integration
description: Mark prompts, command lines and output, and how commands end.
tags: [shell, marks, osc-133, osc-633]
---

# Shell integration

Shells mark where prompts, command lines and output start, and how commands
end. The calls are methods of `Terminal`.

| Sequence                 | Form                             | Call                                       |
|--------------------------|----------------------------------|--------------------------------------------|
| OSC 133 A, OSC 633 A     | `OSC 133 ; A ST`                 | `mark_prompt`                              |
| OSC 133 A `k=s`, P `k=s` | `OSC 133 ; P ; k=s ST`           | `mark_prompt(continuation: true)`          |
| OSC 133 C, OSC 633 C     | `OSC 133 ; C ; cmdline_url=… ST` | `mark_output(command_line)`                |
| OSC 633 E                | `OSC 633 ; E ; COMMAND LINE ST`  | the command line of the next `mark_output` |
| OSC 133 D, OSC 633 D     | `OSC 133 ; D ; 0 ST`             | `mark_command_finished(exit_code)`         |
| OSC 1337 SetMark         | `OSC 1337 ; SetMark ST`          | `set_mark`                                 |
| OSC 133 A `redraw=0`     | `OSC 133 ; A ; redraw=0 ST`      | `redraws_prompt = false`                   |

```crystal
term.mark_prompt
term.write("$ ")
term.mark_output("ls -l")
term.write("total 0\n")
term.mark_command_finished(0)

term.command_line        # => "ls -l"
term.last_command_output # => "total 0\n"
term.scroll_to_prompt(-1)
term.scroll_to_mark(-1)
term.cell(0, 0).mark     # => LineMark::Prompt
```

## Commands

`commands` lists the commands whose output is on the screen or in the history,
the oldest first:

```crystal
command = term.commands.last
command.command_line # => "ls -l"
command.exit_code    # => 0; nil while it runs or when not told
command.running?
command.failed?
command.rows         # from its prompt to the end of its output
command.output_rows  # negative rows are history

term.command_output(command)
term.command_at(-3)  # the command on a row
if failed = term.commands.reverse_each.find(&.failed?)
  term.scroll_to_command(failed)
end
```

- A command is listed once `mark_output` came, and goes with the row its output
  starts on.
- Its rows hold until the terminal scrolls or is resized. `command_output` and
  `scroll_to_command` find it wherever it is by then.
- A new prompt ends a command that `mark_command_finished` did not.
- `Emulator#capture` and `#save` keep command lines and exit codes.

## Notes

- `mark_prompt` emits `Event::Prompt`, `mark_output` emits
  `Event::CommandStarted` with the command line, `mark_command_finished` emits
  `Event::CommandFinished` with the exit code and command line. Your app acts on
  them; see [The host](https://github.com/asekii-org/tesserula/blob/main/guides/host.md).
- A command that failed marks its prompt so (`LineMark::Failed`).
- OSC 133 B (end of the prompt) needs no call.
- A shell draws its prompt again after a resize unless it says `redraw=0`;
  with `redraws_prompt?`, `resize` blanks the prompt the cursor is in instead of
  rewrapping it.
- Clicks in the prompt are `Emulator`'s (`Emulator#click_prompt`): a left
  click for a shell that takes them (`click_events=`), else arrow keys, or
  `CSI 1 u` and `CSI 1;1 u` for one that asks with `special_key=1`. tesserula's
  `Runner` sends it for plain left clicks at the bottom of the history while
  the program reports no mouse.

Back to [Protocols](../protocols.md).
