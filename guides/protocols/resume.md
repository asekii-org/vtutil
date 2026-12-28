---
title: Program resume
description: Report the command that starts a program again where it left off.
tags: [resume, programs, osc-7577]
---

# Program resume

Programs report the command that starts them again where they left off, so a
host can do so after a restart. The calls are methods of
`Tesserula::Resume::Records` (`require "tesserula/program"`).

| Sequence           | Form                                                              | Call                     |
|--------------------|-------------------------------------------------------------------|--------------------------|
| OSC 7577           | `OSC 7577 ; pid=PID:time=UNIX:argv=B64,B64:cwd=B64:mac=SHA256 ST` | `report(pid, argv, cwd)` |
| OSC 7577 `clear=1` | `OSC 7577 ; pid=PID:time=UNIX:clear=1:mac=SHA256 ST`              | `clear(pid)`             |

```crystal
records = Tesserula::Resume::Records.new(leader_pid)
records.on_change { |record, change| p record.argv, change }
records.report(pid, ["codex", "resume", "f00"], "/home/me/src")
if record = records.latest
  verdict = records.verdict(record)
  argv = verdict.argv
  start(argv, record.directory) if argv && verdict.trusted?
end
```

- The `mac` is the SHA-256 of the report before it, a `:` and a token the
  program finds in `OSC7577_TOKEN`. `Emulator` checks it, the time (within
  60 seconds) and the form; set `Emulator#resume_token` and hand the reports of
  `Emulator#on_resume` to `report`, or `clear` when the command is nil.
- `report` refuses processes of other users, outside the leader's tree or on
  another terminal line.
- `verdict` rebuilds the command from `Resume::Rules`; see
  [Programs](https://github.com/asekii-org/tesserula/blob/main/guides/programs.md).
- A program written in Crystal builds signed reports with
  `Report.resume(argv, token, cwd: dir)` and `Report.clear_resume`
  (`require "vtutil/vt/report"`); `Report.token` reads `OSC7577_TOKEN`.

Back to [Protocols](../protocols.md).
