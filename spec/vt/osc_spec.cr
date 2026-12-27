require "./spec_helper"

alias E = VTUtil::Terminal::Event

private def events(t) : Array(VTUtil::Terminal::AnyEvent)
  list = [] of VTUtil::Terminal::AnyEvent
  t.each_event { |e| list << e }
  list
end

describe VTUtil::Emulator do
  it "stores hyperlinks with the text (OSC 8)" do
    t = term(20, 2)
    t.feed("\e]8;id=x;https://a.b\aab\e]8;;\ac")
    t.cell(0, 0).link.should eq VTUtil::Link.new("x", "https://a.b")
    t.cell(1, 0).link.try(&.uri).should eq "https://a.b"
    t.cell(2, 0).link.should be_nil
  end

  it "keeps links through scrolling and copying between pages" do
    t = term(10, 2, history: 100)
    t.feed("\e]8;;u\alink\e]8;;\a\r\n\r\n\r\n")
    t.cell(0, -2).link.try(&.uri).should eq "u"
  end

  it "sets and asks for the clipboard (OSC 52)" do
    t = term(read_clipboard: true)
    t.feed("\e]52;c;aGk=\a\e]52;p;?\a")
    list = events(t)
    list[0].should eq E::Clipboard.new(:clipboard, "hi")
    read = list[1].as(E::ClipboardRead)
    read.target.should eq VTUtil::Terminal::ClipboardTarget::Primary
    read.reply.call("yo".to_slice)
    String.new(t.take_output).should eq "\e]52;p;eW8=\e\\"
  end

  it "refuses to read the clipboard unless allowed (OSC 52)" do
    t = term
    t.feed("\e]52;c;?\a")
    events(t).should be_empty
    t.output?.should be_false
    t.options = t.options.copy_with(read_clipboard: true)
    t.feed("\e]52;c;?\a")
    events(t).size.should eq 1
  end

  it "sets, reports and resets colors (OSC 4, 10, 11, 104, 110)" do
    t = term
    reply(t, "\e]4;1;?\a").should eq "\e]4;1;rgb:cdcd/0000/0000\a"
    t.feed("\e]4;1;#102030\e\\\e]10;rgb:ff/80/00\a")
    t.colors[1].should eq({0x10_u8, 0x20_u8, 0x30_u8})
    t.colors.changed?(VTUtil::Palette::FOREGROUND).should eq({255_u8, 128_u8, 0_u8})
    reply(t, "\e]10;?\e\\").should eq "\e]10;rgb:ffff/8080/0000\e\\"
    t.feed("\e]104;1\a\e]110\a")
    t.colors.changed?(1_u32).should be_nil
    t.colors.changed?(VTUtil::Palette::FOREGROUND).should be_nil
    events(t).count(&.is_a?(E::ColorsChanged)).should eq 4
  end

  it "takes the embedder's colors as defaults" do
    t = term
    t.colors.set_default(VTUtil::Palette::BACKGROUND, {1_u8, 2_u8, 3_u8})
    reply(t, "\e]11;?\a").should eq "\e]11;rgb:0101/0202/0303\a"
  end

  it "reports the working directory (OSC 7)" do
    t = term
    t.feed("\e]7;file://host/tmp\a")
    t.working_directory.should eq "file://host/tmp"
    events(t).should eq [E::WorkingDirectory.new("file://host/tmp", "host", "/tmp")]
  end

  it "decodes the path of a file URI and turns kitty's into one (OSC 7)" do
    t = term
    t.feed("\e]7;file:///a%20b/c\a\e]7;kitty-shell-cwd://h/x\a")
    events(t).should eq [
      E::WorkingDirectory.new("file:///a%20b/c", nil, "/a b/c"),
      E::WorkingDirectory.new("file://h/x", "h", "/x"),
    ]
  end

  it "reports finished commands with their exit code (OSC 133 D)" do
    t = term
    t.feed("\e]133;D;2\a\e]133;D\a")
    events(t).should eq [E::CommandFinished.new(2), E::CommandFinished.new(nil)]
  end

  it "marks prompts and output (OSC 133)" do
    t = term(10, 3, history: 100)
    t.feed("\e]133;A\a$ ls\r\n\e]133;C\aa\r\nb\r\n\e]133;D;1\a\e]133;A\a$ ")
    t.last_command_output.should eq "a\nb"
    t.feed("\r\n\r\n\r\n")
    t.scroll_to_prompt(-1).should be_true
    t.scroll_to_prompt(-1).should be_true
    t.view_ref(0).flags.failed?.should be_true
  end

  it "copies the last command's output up to where the command finished" do
    t = term(10, 6, history: 100)
    t.feed("\e]133;A\a$ ls\r\n\e]133;C\aa\r\nb\r\n\e]133;D;0\alater\r\n")
    t.last_command_output.should eq "a\nb"
    t.feed("\e]133;A\a$ x\r\n\e]133;C\aab\e]133;D;0\acd\r\n")
    t.last_command_output.should eq "ab"
    t.feed("\e]133;A\a$ y\r\n\e]133;C\a\e]133;D;0\anothing\r\n")
    t.last_command_output.should eq ""
  end

  it "keeps where the last command's output ended in a capture" do
    t = term(10, 6, history: 100)
    t.feed("\e]133;A\a$ ls\r\n\e]133;C\aa\r\nbc\e]133;D;0\ad\r\nlater\r\n")
    copy = term(10, 6, history: 100)
    copy.feed(t.capture(state: true))
    copy.last_command_output.should eq "a\nbc"
  end

  it "keeps the marks of prompts, output and SetMark when the text reflows" do
    t = term(20, 3, history: 100)
    t.feed("\e]133;A\a$ a long command line\r\n\e]133;C\aout\r\n\e]1337;SetMark\amarked\r\n\e]133;D;1\a\e]133;A\a$ ")
    t.feed("\r\n" * 4)
    t.resize(8, 3)
    t.last_command_output.should eq "out\nmarked"
    t.scroll_to_prompt(-1).should be_true
    t.view_ref(0).flags.prompt?.should be_true
    t.scroll_to_prompt(-1).should be_true
    t.view_ref(0).flags.failed?.should be_true
    t.scroll_to_bottom
    t.scroll_to_mark(-1).should be_true
    t.view_ref(0).flags.mark?.should be_true
    t.resize(30, 3)
    t.scroll_to_prompt(-1).should be_true
    t.view_ref(0).flags.prompt?.should be_true
  end

  it "draws scaled text (OSC 66)" do
    t = term(10, 4)
    t.feed("a\e]66;s=2;hi\ab")
    t.cursor.should eq({6, 0})
    m = t.cell(1, 0).multicell.not_nil!
    {m.scale, m.cols, m.dx, m.dy}.should eq({2, 4, 0, 0})
    t.cell(1, 0).cluster.should eq "hi"
    t.cell(4, 1).multicell.not_nil!.dy.should eq 1
    t.row_text(0).should eq "ahi   b"
  end

  it "draws parts of scaled characters (OSC 66 x, y, c, r)" do
    t = term(10, 4)
    t.feed("\e]66;s=2:w=1:y=1:r=1;A\a")
    t.cursor.should eq({2, 0})
    m = t.cell(0, 0).multicell.not_nil!
    {m.dx, m.dy, m.part}.should eq({0, 1, {0, 1, 2, 1}})
    t.cell(1, 0).multicell.not_nil!.dx.should eq 1
    t.cell(0, 1).multicell.should be_nil
    t.row_text(0).should eq "A"
    t.feed("\r\n\e]66;w=2:c=1;猫\a|")
    t.cell(0, 1).multicell.not_nil!.part.should eq({0, 0, 1, 1})
    t.row_text(1).should eq "猫|"
    # Out of the block, or without a width: ignored.
    {"s=2:w=1:x=2", "s=2:w=1:y=1:r=2", "s=2:x=1", "s=2:w=1:c=-1"}.each do |keys|
      t.feed("\e[H\e[2J\e]66;#{keys};B\a")
      t.row_text(0).should eq ""
    end
  end
end
