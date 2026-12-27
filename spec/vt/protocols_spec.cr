require "./spec_helper"

private alias E = VTUtil::Terminal::Event
private alias Mode = VTUtil::Emulator::Mode

private def events(t) : Array(VTUtil::Terminal::AnyEvent)
  list = [] of VTUtil::Terminal::AnyEvent
  t.each_event { |e| list << e }
  list
end

private def b64(s : String) : String
  Base64.strict_encode(s)
end

describe VTUtil::Emulator do
  describe "reports" do
    it "reports the version (XTVERSION)" do
      reply(term, "\e[>q").should eq "\eP>|vtutil(#{VTUtil::VERSION})\e\\"
    end

    it "reports the embedding program's name and version (XTVERSION)" do
      reply(term(name: "app", version: "2.1.0"), "\e[>q").should eq "\eP>|app(2.1.0)\e\\"
    end

    it "answers capability queries (XTGETTCAP)" do
      t = term
      reply(t, "\eP+q#{"Co".to_slice.hexstring}\e\\").should eq "\eP1+r#{"Co".to_slice.hexstring}=#{"256".to_slice.hexstring}\e\\"
      reply(t, "\eP+q#{"zz".to_slice.hexstring}\e\\").should eq "\eP0+r#{"zz".to_slice.hexstring}\e\\"
    end

    it "reports the color scheme (DSR 996, mode 2031)" do
      t = term
      reply(t, "\e[?996n").should eq "\e[?997;1n"
      reply(t, "\e[?2031h").should eq ""
      t.colors.set_default(VTUtil::Palette::BACKGROUND, {255_u8, 255_u8, 255_u8})
      t.color_scheme_changed
      String.new(t.take_output).should eq "\e[?997;2n"
    end

    it "reports visibility (DSR 998, mode 2033)" do
      t = term
      reply(t, "\e[?998n").should eq "\e[?999;1n"
      t.feed("\e[?2033h")
      t.take_output
      t.visible = false
      String.new(t.take_output).should eq "\e[?999;2n"
    end

    it "reports the size in band (mode 2048)" do
      t = term(10, 5)
      reply(t, "\e[?2048h").should start_with "\e[48;5;10;"
      t.take_output
      t.resize(12, 6)
      String.new(t.take_output).should start_with "\e[48;6;12;"
    end
  end

  describe "colors" do
    it "pushes, reports and pops colors (XTPUSHCOLORS)" do
      t = term
      t.feed("\e[#P\e]10;#102030\a")
      reply(t, "\e[#R").should eq "\e[?1;1#Q"
      t.feed("\e[#Q")
      reply(t, "\e]10;?\a").should_not contain "1010/2020/3030"
      t.feed("\e]30001\a\e]11;#010203\a\e]30101\a")
      reply(t, "\e]11;?\a").should_not contain "0101/0202/0303"
    end

    it "sets selection colors (OSC 17, 19, 117, 119)" do
      t = term
      t.feed("\e]17;#112233\a")
      t.colors[VTUtil::Palette::SELECTION_BACKGROUND].should eq({0x11_u8, 0x22_u8, 0x33_u8})
      t.feed("\e]117\a")
      t.colors[VTUtil::Palette::SELECTION_BACKGROUND].should_not eq({0x11_u8, 0x22_u8, 0x33_u8})
    end

    it "queries, sets and resets colors by name (OSC 21)" do
      t = term
      t.feed("\e]21;foreground=#abcdef\e\\")
      reply(t, "\e]21;foreground=?\e\\").should eq "\e]21;foreground=rgb:ab/cd/ef\e\\"
      reply(t, "\e]21;nope=?;url_color=?\e\\").should eq "\e]21;unknown=bm9wZQ;unknown=dXJsX2NvbG9y\e\\"
    end

    it "makes colors dynamic with an empty value and resets them without one (OSC 21)" do
      t = term
      reply(t, "\e]21;selection_background=?;visual_bell=?\e\\").should eq "\e]21;selection_background=;visual_bell=\e\\"
      t.feed("\e]21;cursor=red@0.5;visual_bell=#102030;selection_background=#010203\e\\")
      reply(t, "\e]21;cursor=?;visual_bell=?\e\\").should eq "\e]21;cursor=rgb:ff/00/00;visual_bell=rgb:10/20/30\e\\"
      t.feed("\e]21;cursor=;selection_background=;foreground=;1=\e\\")
      reply(t, "\e]21;cursor=?;selection_background=?\e\\").should eq "\e]21;cursor=;selection_background=\e\\"
      t.colors.dynamic?(VTUtil::Palette::CURSOR).should be_true
      t.colors.dynamic?(VTUtil::Palette::FOREGROUND).should be_false
      copy = term
      copy.feed(t.capture(state: true))
      copy.colors.dynamic?(VTUtil::Palette::CURSOR).should be_true
      copy.colors.visual_bell.should eq({0x10_u8, 0x20_u8, 0x30_u8})
      t.feed("\e]21;cursor;visual_bell\e\\")
      t.colors.dynamic?(VTUtil::Palette::CURSOR).should be_false
      t.colors.visual_bell.should be_nil
    end
  end

  describe "OSC" do
    it "sets and stacks the pointer shape (OSC 22)" do
      t = term
      t.feed("\e]22;pointer\a")
      t.pointer_shape.should eq VTUtil::PointerShape::Pointer
      t.feed("\e]22;>wait\a")
      t.pointer_shape.should eq VTUtil::PointerShape::Wait
      t.feed("\e]22;<\a")
      t.pointer_shape.should eq VTUtil::PointerShape::Pointer
      events(t).should contain E::PointerChanged.new(VTUtil::PointerShape::Wait)
    end

    it "sets the app id, empty for the host's own (OSC 176)" do
      t = term
      t.feed("\e]176;org.example.app\a")
      t.app_id.should eq "org.example.app"
      t.feed("\e]176;\e\\")
      t.app_id.should be_empty
      events(t).should eq [E::AppId.new("org.example.app"), E::AppId.new("")]
    end

    it "reports the working directory (OSC 9;9)" do
      t = term
      t.feed("\e]9;9;\"/tmp/x\"\a")
      events(t).should eq [E::WorkingDirectory.new("file://#{System.hostname}/tmp/x", System.hostname.presence, "/tmp/x")]
    end

    it "sets user variables (OSC 1337 SetUserVar)" do
      t = term
      t.feed("\e]1337;SetUserVar=a=#{b64("hi")}\a\e]1337;SetUserVar=a\a")
      events(t).should eq [E::UserVar.new("a", "hi"), E::UserVar.new("a", nil)]
      t.user_vars.should be_empty
    end

    it "opens and ends systemd contexts (OSC 3008)" do
      t = term
      t.feed("\e]3008;start=a;type=remote;user=me;hostname=here;targethost=there\aok")
      t.feed("\e]3008;start=b;type=elevate;user=me;targetuser=root;cwd=/tmp;cmdline=a\\x3bb\a")
      t.row_text(0).should start_with "ok"
      remote = VTUtil::Terminal::Context.new(:remote, user: "me", hostname: "there")
      root = VTUtil::Terminal::Context.new(:elevate, user: "root", directory: "/tmp", command_line: "a;b")
      t.contexts.should eq [remote, root]
      t.feed("\e]3008;end=x;exit=success\a\e]3008;end=a;exit=failure;status=3\a")
      t.contexts.should be_empty
      events(t).should eq [E::ContextStarted.new(remote), E::ContextStarted.new(root),
                           E::ContextEnded.new(root, nil), E::ContextEnded.new(remote, 3)]
    end

    it "ends a context that succeeded with exit code 0 (OSC 3008)" do
      t = term
      t.feed("\e]3008;start=c;type=container;container=box\a\e]3008;start=c;type=shell\a\e]3008;end=c;exit=success\a")
      box = VTUtil::Terminal::Context.new(:container, name: "box")
      events(t).should eq [E::ContextStarted.new(box), E::ContextEnded.new(box, 0)]
    end

    it "ends the program's own context when the host opened one (OSC 3008)" do
      t = term
      t.start_context(VTUtil::Terminal::Context::Kind::App)
      t.feed("\e]3008;start=a;type=shell\a")
      t.start_context(VTUtil::Terminal::Context::Kind::Command)
      t.feed("\e]3008;end=a;status=1\a")
      t.contexts.should eq [VTUtil::Terminal::Context.new(:app)]
      t.end_context
      t.feed("\e]3008;start=b;type=shell\a")
      t.end_context
      t.start_context(VTUtil::Terminal::Context::Kind::App)
      t.feed("\e]3008;end=b\a")
      t.contexts.should eq [VTUtil::Terminal::Context.new(:app)]
    end

    it "forgets contexts on a reset (OSC 3008)" do
      t = term
      t.feed("\e]3008;start=a;type=shell\a\ec\e]3008;start=a;type=command\a")
      t.contexts.should eq [VTUtil::Terminal::Context.new(:command)]
    end

    it "sets the title and marks prompts with ConEmu's OSC 9;3 and 9;12" do
      t = term
      t.feed("\e]9;3;tab\a\e]9;12\a$ ")
      t.title.should eq "tab"
      t.cell(0, 0).mark.prompt?.should be_true
    end
  end

  describe "clipboard (OSC 5522)" do
    it "reads by MIME type when allowed" do
      t = term(read_clipboard: true)
      t.terminal.on_event do |event|
        case event
        when E::ClipboardRead  then event.reply.call(event.mime == "text/plain" ? "hi".to_slice : nil)
        when E::ClipboardTypes then event.reply.call(["text/plain", "text/html"])
        end
      end
      reply(t, "\e]5522;type=read:id=r1;#{b64("text/plain image/png .")}\e\\").should eq [
        "\e]5522;type=read:status=OK:id=r1\e\\",
        "\e]5522;type=read:status=DATA:id=r1:mime=#{b64("text/plain")};#{b64("hi")}\e\\",
        "\e]5522;type=read:status=DATA:id=r1:mime=#{b64(".")};#{b64("text/plain\ntext/html\n")}\e\\",
        "\e]5522;type=read:status=DONE:id=r1\e\\",
      ].join
    end

    it "answers a read the host answers later" do
      t = term(read_clipboard: true)
      later = [] of Proc(Bytes?, Nil)
      t.terminal.on_event { |event| later << event.reply if event.is_a?(E::ClipboardRead) }
      sent = [] of String
      t.emulator.on_output { |bytes| sent << String.new(bytes) }
      t.feed("\e]5522;type=read:loc=primary;#{b64("text/plain")}\e\\")
      sent.should be_empty
      later.first.call("x".to_slice)
      sent.join.should eq "\e]5522;type=read:status=OK:loc=primary\e\\" \
                          "\e]5522;type=read:status=DATA:mime=#{b64("text/plain")};#{b64("x")}\e\\" \
                          "\e]5522;type=read:status=DONE\e\\"
    end

    it "answers ENOSYS where the host cannot read the clipboard" do
      t = term(read_clipboard: true)
      t.terminal.on_event { |event| event.unavailable.try(&.call) if event.is_a?(E::ClipboardRead) }
      reply(t, "\e]5522;type=read:id=r;#{b64("text/plain")}\e\\").should eq "\e]5522;type=read:status=ENOSYS:id=r\e\\"
    end

    it "refuses a read" do
      t = term
      reply(t, "\e]5522;type=read;#{b64("text/plain")}\e\\").should eq "\e]5522;type=read:status=EPERM\e\\"
    end

    it "writes text and aliases" do
      t = term
      out = reply(t, "\e]5522;type=write:loc=primary:id=w\e\\" \
                     "\e]5522;type=wdata:mime=#{b64("text/plain")};#{b64("he")}\e\\" \
                     "\e]5522;type=wdata:mime=#{b64("text/plain")};#{b64("y")}\e\\" \
                     "\e]5522;type=walias:mime=#{b64("text/plain")};#{b64("UTF8_STRING")}\e\\" \
                     "\e]5522;type=wdata\e\\")
      out.should eq "\e]5522;type=write:status=DONE:id=w\e\\"
      ev = events(t).first.as(E::Clipboard)
      ev.target.should eq VTUtil::Terminal::ClipboardTarget::Primary
      ev.text.should eq "hey"
      ev.data.not_nil!.keys.sort.should eq ["UTF8_STRING", "text/plain"]
    end

    it "aborts a write with bad data" do
      t = term
      reply(t, "\e]5522;type=write\e\\\e]5522;type=wdata:mime=#{b64("text/plain")};!!\e\\")
        .should eq "\e]5522;type=write:status=EINVAL\e\\"
    end

    it "turns a paste into a paste event with a one-time password (mode 5522)" do
      t = term
      t.feed("\e[?5522h")
      t.take_output
      t.paste("secret")
      sent = String.new(t.take_output)
      sent.should_not contain "secret"
      pw = Base64.decode_string(sent.match(/:pw=([^:;\e]+)/).not_nil![1])
      reply(t, "\e]5522;type=read:pw=#{b64(pw)};#{b64("text/plain")}\e\\").should contain b64("secret")
      reply(t, "\e]5522;type=read:pw=#{b64(pw)};#{b64("text/plain")}\e\\").should contain "EPERM"
    end

    it "asks the host, which may allow a named password for good" do
      t = term
      t.terminal.on_event { |event| event.reply.call("hi".to_slice) if event.is_a?(E::ClipboardRead) }
      asks = [] of VTUtil::ClipboardAsk
      t.emulator.on_clipboard_ask { |ask| asks << ask }
      named = "\e]5522;type=read:name=#{b64("vim")}:pw=#{b64("p1")};#{b64("text/plain")}\e\\"
      reply(t, named).should eq ""
      asks.last.name.should eq "vim"
      asks.last.mimes.should eq ["text/plain"]
      asks.last.allow(always: true)
      String.new(t.take_output).should contain b64("hi")
      reply(t, named).should contain b64("hi")
      asks.size.should eq 1
      # Another password, or one without a name, asks again.
      reply(t, "\e]5522;type=read:name=#{b64("vim")}:pw=#{b64("p2")};#{b64("text/plain")}\e\\")
      reply(t, "\e]5522;type=read:pw=#{b64("p1")};#{b64("text/plain")}\e\\")
      asks.size.should eq 3
      asks[2].name.should be_nil
      asks[2].allow(always: true)
      asks[1].deny
      asks[1].allow
      String.new(t.take_output).should eq "\e]5522;type=read:status=OK\e\\" \
                                          "\e]5522;type=read:status=DATA:mime=#{b64("text/plain")};#{b64("hi")}\e\\" \
                                          "\e]5522;type=read:status=DONE\e\\" \
                                          "\e]5522;type=read:status=EPERM\e\\"
      reply(t, "\e]5522;type=read:pw=#{b64("p1")};#{b64("text/plain")}\e\\").should eq ""
      t.feed("\ec")
      reply(t, named).should eq ""
    end

    it "refuses reads nobody allows" do
      reply(term, "\e]5522;type=read;#{b64("text/plain")}\e\\").should eq "\e]5522;type=read:status=EPERM\e\\"
    end
  end

  describe "screen" do
    it "turns the input method off and on (modes 737769 and 8441)" do
      t = term
      events = [] of Bool
      t.terminal.on(VTUtil::Terminal::Event::InputMethod) { |ev| events << ev.on }
      reply(t, "\e[?737769$p").should eq "\e[?737769;1$y"
      t.feed("\e[?737769l")
      t.terminal.input_method?.should be_false
      reply(t, "\e[?8441$p").should eq "\e[?8441;2$y"
      t.feed("\e[?8441h")
      t.terminal.input_method?.should be_true
      t.feed("\e[?737769l\ec")
      t.terminal.input_method?.should be_true
      events.should eq [false, true, false, true]
    end

    it "scrolls history back onto the screen (CSI + T)" do
      t = term(5, 2, history: 10)
      t.feed("a\r\nb\r\nc")
      t.history_size.should eq 1
      t.feed("\e[+T")
      t.history_size.should eq 0
      lines(t).should eq ["a", "b"]
    end

    it "adds, reports and removes extra cursors (CSI > SP q)" do
      t = term
      reply(t, "\e[> q").should eq "\e[>1;2;3;29;30;40;100;101 q"
      t.feed("\e[>1;2:2:3 q")
      reply(t, "\e[>100 q").should eq "\e[>100;1:2:2:3 q"
      t.extra_cursors.should eq [{2, 1, VTUtil::Terminal::CursorStyle::SteadyBlock}]
      t.feed("\e[>40;2:255:0:0 q")
      t.extra_cursor_color.should eq VTUtil::Color.rgb(255, 0, 0)
      reply(t, "\e[>101 q").should eq "\e[>101;30:0;40:2:255:0:0 q"
      t.feed("\e[>0;4 q")
      reply(t, "\e[>100 q").should eq "\e[>100 q"
    end

    it "switches synchronized output with DCS =1s and =2s" do
      t = term
      t.feed("\eP=1s\e\\")
      t.mode?(Mode::SynchronizedOutput).should be_true
      t.feed("\eP=2s\e\\")
      t.mode?(Mode::SynchronizedOutput).should be_false
    end
  end

  describe "input" do
    it "turns signal keys into signals (mode 19997)" do
      t = term
      got = [] of UInt8
      t.emulator.on_signal_key { |b| got << b; b == 3_u8 }
      t.key(VTUtil::KeyEvent.new(nil, 0x63_u32, VTUtil::Mods::Control, text: "c"))
      got.should be_empty
      t.take_output
      t.feed("\e[?19997h")
      t.key(VTUtil::KeyEvent.new(nil, 0x63_u32, VTUtil::Mods::Control, text: "c")).should be_true
      got.should eq [3_u8]
      t.take_output.should be_empty
    end
  end

  describe "smooth scrolling (OSC 2254)" do
    it "answers plain and feature queries" do
      t = term
      reply(t, "\e]2254;a=q\e\\").should eq "\e]2254;a=q:n=4\e\\"
      reply(t, "\e]2254;a=q:e=d:o=h:k=3:x=1\e\\").should eq "\e]2254;a=q:e=d:o=h:k=3\e\\"
      reply(t, "\e]2254;a=q:e=s:P=0\e\\").should eq "\e]2254;a=q:e=s:P=0\e\\"
      reply(t, "\e]2254;a=q:e=z\e\\").should eq "\e]2254;a=q\e\\"
      reply(t, "\e]2254;a=q:z=1\e\\").should eq ""
      reply(t, "\e]2254;a=q:i=7\e\\").should eq "\e]2254;a=q:i=7\e\\"
    end

    it "moves cells by whole rows and keeps the rows that left" do
      t = term(history: 0)
      t.feed("a\r\nb\r\nc\r\nd\r\ne")
      t.feed("\e]2254;a=d:i=1:y=2:h=3:k=2\e\\")
      t.feed("\e]2254;a=s:i=1:d=16\e\\")
      lines(t).map(&.strip).should eq ["a", "c", "d", "", "e"]
      reply(t, "\e]2254;a=q:i=1\e\\").should eq "\e]2254;a=q:i=1:P=16:r=0:b=1:f=0\e\\"
      t.feed("\e]2254;a=s:i=1:d=-16\e\\")
      lines(t).map(&.strip).should eq ["a", "b", "c", "d", "e"]
      reply(t, "\e]2254;a=q:i=1\e\\").should eq "\e]2254;a=q:i=1:P=0:r=0:b=0:f=1\e\\"
    end

    it "keeps a pixel offset below a row" do
      t = term(history: 0)
      t.feed("a\r\nb\r\nc")
      t.feed("\e]2254;a=d:i=1\e\\\e]2254;a=s:i=1:d=8\e\\")
      lines(t).first.strip.should eq "b"
      reply(t, "\e]2254;a=q:i=1\e\\").should eq "\e]2254;a=q:i=1:P=8:r=8:b=1:f=0\e\\"
      t.feed("\e]2254;a=s:i=1:P=0\e\\")
      lines(t).first.strip.should eq "a"
      reply(t, "\e]2254;a=q:i=1\e\\").should eq "\e]2254;a=q:i=1:P=0:r=0:b=0:f=1\e\\"
    end

    it "scrolls columns of horizontal regions" do
      t = term(history: 0)
      t.feed("abcdef")
      t.feed("\e]2254;a=d:i=1:o=h:w=6:h=1:k=2\e\\\e]2254;a=s:i=1:d=16\e\\")
      t.row_text(0).rstrip.should eq "cdef"
      t.feed("\e]2254;a=s:i=1:d=-16\e\\")
      t.row_text(0).rstrip.should eq "abcdef"
    end

    it "pushes rows of a top full-width region into the history" do
      t = term(history: 100)
      t.feed("a\r\nb\r\nc\r\nd\r\ne")
      t.feed("\e]2254;a=d:i=1:h=3\e\\\e]2254;a=s:i=1:d=16\e\\")
      t.history_size.should eq 1
      lines(t).map(&.strip).should eq ["b", "c", "", "d", "e"]
      t.feed("\e]2254;a=s:i=1:d=-16\e\\")
      t.history_size.should eq 0
      lines(t).map(&.strip).should eq ["a", "b", "c", "d", "e"]
    end

    it "discards kept rows when the screen scrolls under the region" do
      t = term(history: 0)
      t.feed("a\r\nb\r\nc\r\nd\r\ne")
      t.feed("\e]2254;a=d:i=1:y=2:h=3\e\\\e]2254;a=s:i=1:d=24\e\\")
      t.feed("\e[2;4r\e[4H\n\e[r")
      reply(t, "\e]2254;a=q:i=1\e\\").should eq "\e]2254;a=q:i=1:P=24:r=0:b=0:f=0\e\\"
    end

    it "removes regions on reset and resize" do
      t = term
      t.feed("\e]2254;a=d:i=1:h=1\e\\\e]2254;a=d:i=2:y=2\e\\")
      t.smooth_regions.size.should eq 2
      t.feed("\e]2254;a=r:i=1\e\\")
      t.smooth_regions.map(&.y).should eq [1]
      t.smooth_region?(1).should be_nil
      t.resize(12, 6)
      t.smooth_regions.should be_empty
      t.feed("\e]2254;a=d:i=1\e\\\ec")
      t.smooth_regions.should be_empty
    end
  end
end
