require "./spec_helper"

private alias Terminal = VTUtil::Terminal

# A prompt with *line* typed at it, its *output* and its exit *code*.
private def ran(line : String, output : String = "", code : Int32 = 0) : String
  "\e]133;A\a$ #{line}\r\n\e]133;C;cmdline_url=#{URI.encode_path_segment(line)}\a#{output}\e]133;D;#{code}\a"
end

private def outputs(t : Rig) : Array(String?)
  t.terminal.commands.map { |command| t.terminal.command_output(command) }
end

private def told(t : Rig)
  t.terminal.commands.map { |c| {c.command_line, c.exit_code, c.running?, c.rows, c.output_rows, t.terminal.command_output(c)} }
end

describe "Terminal#commands" do
  it "lists commands with their exit code, rows and output" do
    t = term(20, 10)
    t.feed(ran("ls", "a\r\nb\r\n") + ran("false", code: 1) + ran("printf x", "x") + "\e]133;A\a$ ")
    commands = t.terminal.commands
    commands.map(&.command_line).should eq ["ls", "false", "printf x"]
    commands.map(&.exit_code).should eq [0, 1, 0]
    commands.map(&.failed?).should eq [false, true, false]
    commands.map(&.rows).should eq [0...3, 3...4, 4...6]
    commands.map(&.output_rows).should eq [1...3, 4...4, 5...6]
    outputs(t).should eq ["a\nb", "", "x"]
    t.terminal.last_command_output.should eq "x"
    commands.map(&.id).should eq commands.map(&.id).sort.uniq
  end

  it "tells a running command from one that ended without a code" do
    t = term(20, 10)
    t.feed("\e]133;A\a$ a\r\n\e]133;C\aone\r\n")
    command = t.terminal.commands.first
    command.running?.should be_true
    command.failed?.should be_false
    t.terminal.command_output(command).should eq "one"
    t.feed("two\e]133;A\a$ ")
    t.terminal.commands.first.running?.should be_false
    t.terminal.commands.first.exit_code.should be_nil
    t.terminal.command_output(command).should eq "one\ntwo"
  end

  it "finds the command on a row" do
    t = term(20, 3)
    t.feed(ran("one", "1\r\n") + ran("two", "2\r\n") + "\e]133;A\a$ ")
    t.terminal.command_at(-2).try(&.command_line).should eq "one"
    t.terminal.command_at(-1).try(&.command_line).should eq "one"
    t.terminal.command_at(0).try(&.command_line).should eq "two"
    t.terminal.command_at(2).should be_nil
  end

  it "reads output that wraps to the last column" do
    t = term(5, 6)
    t.feed(ran("x", "abcdefghij") + "\r\n\e]133;A\a$ ")
    outputs(t).should eq ["abcdefghij"]
  end

  it "takes a command whose output starts at its prompt" do
    t = term(20, 6)
    t.feed("\e]133;A\a$ \e]133;C\a\r\nout\r\n\e]133;D;3\a\e]133;A\a$ ")
    t.terminal.commands.map(&.rows).should eq [0...2]
    t.terminal.commands.first.exit_code.should eq 3
  end

  it "forgets commands with their rows" do
    t = term(20, 4)
    t.feed(ran("ls", "a\r\n") + ran("clear", "\e[H\e[2J") + "\e]133;A\a$ ")
    t.terminal.commands.should be_empty
    t.feed(ran("ls", "a\r\n") + "\r\n" * 5)
    gone = t.terminal.commands.first
    t.terminal.clear_history
    t.terminal.commands.should be_empty
    t.terminal.command_output(gone).should be_nil
    t.terminal.scroll_to_command(gone).should be_false
  end

  it "moves with rows a program inserts or deletes" do
    t = term(20, 8)
    t.feed(ran("ls", "a\r\nb\r\n") + "\e[H\e[2L")
    t.terminal.commands.map(&.output_rows).should eq [3...5]
    outputs(t).should eq ["a\nb"]
    t.feed("\e[H\e[2M")
    t.terminal.commands.map(&.output_rows).should eq [1...3]
  end

  it "keeps the commands of the screen below the alternate screen" do
    t = term(20, 6)
    t.feed(ran("ls", "a\r\n") + "\e]133;A\a$ vi\r\n\e]133;C;cmdline=vi\a\e[?1049htext")
    t.terminal.commands.map(&.command_line).should eq ["ls", "vi"]
    t.feed("\e[?1049l\e]133;D;0\a")
    t.terminal.commands.last.exit_code.should eq 0
    outputs(t).should eq ["a", ""]
  end

  it "reads all a running command drew, wherever its cursor is" do
    t = term(20, 6)
    t.feed("\e]133;A\a$ top\r\n\e]133;C\aone\r\ntwo\r\n\r\n\e[H")
    outputs(t).should eq ["one\ntwo"]
    t.terminal.commands.first.output_rows.should eq 1...3
  end

  it "scrolls to a command" do
    t = term(20, 3)
    t.feed(ran("one", "1\r\n", 1) + ran("two", "2\r\n") * 5)
    failed = t.terminal.commands.find!(&.failed?)
    t.terminal.scroll_to_command(failed).should be_true
    t.terminal.view_offset.should eq t.terminal.history_size
  end

  it "keeps commands apart when the text is rewrapped" do
    t = term(12, 40)
    t.feed(ran("one", "abcdefgh\r\nij") + ran("two") + ran("three", "123456789\r\n", 2) + "\e]133;A\a$ ")
    before = outputs(t)
    before.should eq ["abcdefgh\nij", "", "123456789"]
    [4, 3, 7, 1, 12].each do |cols|
      t.terminal.resize(cols, 40)
      outputs(t).should eq before
      t.terminal.commands.map(&.exit_code).should eq [0, 0, 2]
    end
  end

  it "keeps a prompt on its row when blanks wrapped before it, as zsh writes them" do
    t = term(20, 12)
    t.feed(ran("printf x", "partial%" + " " * 19 + "\r \r") + ran("ls", "a\r\n") + "\e]133;A;redraw=0\a$ ")
    rows = t.terminal.commands.map(&.rows)
    rows.should eq [0...2, 2...4]
    outputs(t).should eq ["partial%", "a"]
    t.terminal.resize(8, 12)
    outputs(t).should eq ["partial%", "a"]
    t.terminal.row_text(t.terminal.commands[1].rows.begin).should contain "$"
    t.terminal.resize(20, 12)
    outputs(t).should eq ["partial%", "a"]
    t.terminal.commands.map(&.rows).should eq rows
  end

  # Pages of this width hold four rows.
  it "keeps commands across pages, and drops them with the history" do
    t = term(4096, 3, history: 20)
    30.times { |n| t.feed(ran("c#{n}", "#{n}\r\n", n)) }
    commands = t.terminal.commands
    commands.size.should be_close(10, 3)
    commands.last.command_line.should eq "c29"
    commands.each do |command|
      command.command_line.should eq "c#{command.exit_code}"
      t.terminal.command_output(command).should eq command.exit_code.to_s
      command.output_rows.begin.should be >= -t.terminal.history_size
    end
    lines = commands.map(&.command_line)
    t.terminal.resize(2048, 3)
    t.terminal.commands.map(&.command_line).should eq lines
    outputs(t).should eq commands.map(&.exit_code.to_s)
  end

  it "keeps commands on rows moved between pages" do
    t = term(4096, 10)
    t.feed(ran("ls", "a\r\n") + "\e[H\e[5L")
    t.terminal.commands.map(&.output_rows).should eq [6...7]
    outputs(t).should eq ["a"]
  end

  it "comes back from a saved terminal" do
    t = term(12, 6)
    t.feed(ran("echo 'a;b' 100% +é\nx", "abc\r\n") + ran("false", code: 1) + ran("printf", "0123456789ab") +
           ran("last", "tail", 7) + "\e]133;A\a$ sleep\r\n\e]133;C;cmdline=sleep\a\r\nz")
    io = IO::Memory.new
    t.emulator.save(io)
    copy = term
    copy.emulator.load(io.rewind)
    told(copy).should eq told(t)
    copy.terminal.commands.last.running?.should be_true
    copy.feed("\e]133;D;5\a")
    copy.terminal.commands.last.exit_code.should eq 5
  end

  it "reads captures without command lines and exit codes" do
    t = term(20, 6)
    t.feed("\e]133;A\e\\\e]133;D;1\e\\$ ls\r\n\e]133;C\e\\out\r\n\e]133;D\e\\\e]133;A\e\\$ ")
    t.terminal.commands.size.should eq 1
    outputs(t).should eq ["out"]
  end
end
