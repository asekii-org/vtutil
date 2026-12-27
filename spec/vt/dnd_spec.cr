require "./spec_helper"
require "file_utils"

private alias Action = VTUtil::DragAction

# The drag and drop events *t* had since the last call.
private def dnd_events(t : Rig) : Array(VTUtil::DragEvent)
  DRAG_EVENTS[t.emulator]?.try { |list| DRAG_EVENTS[t.emulator] = [] of VTUtil::DragEvent; list } || [] of VTUtil::DragEvent
end

private DRAG_EVENTS = {} of VTUtil::Emulator => Array(VTUtil::DragEvent)

# A terminal whose drag and drop events `dnd_events` returns.
private def term : Rig
  t = term(10, 5)
  DRAG_EVENTS[t.emulator] = [] of VTUtil::DragEvent
  t.emulator.on_drag { |e| DRAG_EVENTS[t.emulator] << e }
  t
end

private def sent(t) : String
  String.new(t.take_output)
end

private def osc(text : String) : String
  "\e]72;#{text}\e\\"
end

describe "drag and drop (OSC 72)" do
  it "answers queries and echoes the id" do
    t = term
    reply(t, osc("t=q")).should eq osc("t=q;T=1")
    reply(t, osc("t=q:i=5")).should eq osc("t=q:i=5;T=1")
  end

  it "tells only programs that take drops about drags" do
    t = term
    t.drag_over(1, 2, 10, 20, ["text/plain"], Action::Copy)
    sent(t).should eq ""
    t.feed(osc("t=a"))
    t.accepts_drops?.should be_true
    t.drag_over(1, 2, 10, 20, ["text/plain", "text/uri-list"], Action::Copy | Action::Move)
    sent(t).should eq osc("t=m:x=1:y=2:X=10:Y=20:o=3;text/plain text/uri-list")
    t.drag_over(2, 2, 18, 20, ["text/plain", "text/uri-list"], Action::Copy | Action::Move)
    sent(t).should eq osc("t=m:x=2:y=2:X=18:Y=20:o=3")
    t.drag_leave
    sent(t).should eq osc("t=m:x=-1:y=-1")
    t.feed(osc("t=A"))
    t.accepts_drops?.should be_false
  end

  it "passes the program's choice on" do
    t = term
    t.feed(osc("t=a"))
    t.drag_over(0, 0, 0, 0, ["text/plain"], Action::Copy)
    dnd_events(t)
    t.feed(osc("t=m:o=1;text/plain"))
    ev = dnd_events(t).first.as(VTUtil::DropAccept)
    ev.mimes.should eq ["text/plain"]
    ev.action.should eq Action::Copy
  end

  it "reads the drop through the host in chunks and finishes it" do
    t = term
    t.feed(osc("t=a"))
    t.drop(3, 1, 30, 10, ["text/plain"], Action::Copy)
    sent(t).should eq osc("t=M:x=3:y=1:X=30:Y=10:o=1;text/plain")
    t.feed(osc("t=r:x=1"))
    dnd_events(t).first.as(VTUtil::DropRead).mime.should eq "text/plain"
    t.take_output
    t.drop_data("hello".to_slice)
    sent(t).should eq osc("t=r:x=1:m=1;#{Base64.strict_encode("hello")}") + osc("t=r:x=1:m=0;")
    t.feed(osc("t=r:x=2"))
    sent(t).should eq osc("t=R:x=2;ENOENT")
    t.feed(osc("t=r:o=1"))
    dnd_events(t).first.as(VTUtil::DropFinish).action.should eq Action::Copy
    t.feed(osc("t=r:x=1"))
    sent(t).should eq osc("t=R:x=1;EPERM")
  end

  it "reports a failed read" do
    t = term
    t.feed(osc("t=a"))
    t.drop(0, 0, 0, 0, ["image/png"], Action::Copy)
    t.feed(osc("t=r:x=1"))
    t.take_output
    t.drop_data(nil)
    sent(t).should eq osc("t=R:x=1;EIO")
  end

  it "reads dropped files and directories for remote programs" do
    dir = File.join(Dir.tempdir, "vtutil-dnd-#{Random.rand(1_000_000)}")
    Dir.mkdir_p(File.join(dir, "sub"))
    File.write(File.join(dir, "a.txt"), "data")
    File.write(File.join(dir, "sub", "b"), "bee")
    begin
      t = term
      t.feed(osc("t=a:x=1;1:not-this-machine"))
      t.drop(0, 0, 0, 0, ["text/uri-list"], Action::Copy)
      t.feed(osc("t=r:x=1"))
      t.take_output
      list = "file://#{URI.encode_path(File.join(dir, "a.txt"))}\r\nfile://#{URI.encode_path(dir)}\r\n"
      t.drop_data(list.to_slice)
      sent(t).should contain "t=r:X=1:x=1:m=1;"
      t.feed(osc("t=r:x=1:y=1"))
      sent(t).should eq osc("t=r:x=1:y=1:m=1;#{Base64.strict_encode("data")}") + osc("t=r:x=1:y=1:m=0;")
      t.feed(osc("t=r:x=1:y=2"))
      sent(t).should eq osc("t=r:x=1:y=2:X=2:m=1;#{Base64.strict_encode("a.txt\0sub")}") + osc("t=r:x=1:y=2:X=2:m=0;")
      t.feed(osc("t=r:Y=2:x=2"))
      sent(t).should eq osc("t=r:Y=2:x=2:X=3:m=1;#{Base64.strict_encode("b")}") + osc("t=r:Y=2:x=2:X=3:m=0;")
      t.feed(osc("t=r:Y=3:x=1"))
      sent(t).should eq osc("t=r:Y=3:x=1:m=1;#{Base64.strict_encode("bee")}") + osc("t=r:Y=3:x=1:m=0;")
      t.feed(osc("t=r:x=1:y=9"))
      sent(t).should eq osc("t=R:x=1:y=9;ENOENT")
    ensure
      FileUtils.rm_rf(dir)
    end
  end

  it "starts a drag the program offers on a gesture" do
    t = term
    t.drag_gesture(0, 0, 0, 0).should be_false
    t.feed(osc("t=o:x=1"))
    t.drag_gesture(2, 1, 20, 10).should be_true
    sent(t).should eq osc("t=o:x=2:y=1:X=20:Y=10")
    t.feed(osc("t=o:o=3;text/plain image/png"))
    t.feed(osc("t=p:x=0;#{Base64.strict_encode("hi")}"))
    t.feed(osc("t=P:x=-1"))
    ev = dnd_events(t).first.as(VTUtil::DragStart)
    ev.mimes.should eq ["text/plain", "image/png"]
    ev.actions.should eq Action::Copy | Action::Move
    t.drag_started(true)
    sent(t).should eq osc("t=E;OK")

    t.drag_target("image/png")
    t.drag_action(Action::Move)
    t.drag_dropped
    sent(t).should eq osc("t=e:x=1:y=1") + osc("t=e:x=2:o=2") + osc("t=e:x=3")

    got = [] of Bytes?
    t.emulator.drag_request("text/plain") { |b| got << b }
    String.new(got[0].not_nil!).should eq "hi"
    t.emulator.drag_request("image/png") { |b| got << b }
    sent(t).should eq osc("t=e:x=5:y=1")
    t.feed(osc("t=e:y=1:m=1;#{Base64.strict_encode("PN")}"))
    t.feed(osc("t=e:y=1;#{Base64.strict_encode("G")}"))
    String.new(got[1].not_nil!).should eq "PNG"

    t.drag_finished(false)
    sent(t).should eq osc("t=e:x=4:y=0")
  end

  it "tells the program the action the target confirmed" do
    {
      {false, Action::Move, ":o=2"}, {false, Action::Copy, ":o=1"},
      {false, Action::None, ":o=0"}, {true, Action::Move, ""},
    }.each do |(cancelled, performed, o)|
      t = term
      t.feed(osc("t=o:x=1"))
      t.drag_gesture(0, 0, 0, 0)
      t.feed(osc("t=o:o=3;text/plain"))
      t.feed(osc("t=P:x=-1"))
      t.drag_started(true)
      t.take_output
      t.drag_finished(cancelled, performed)
      sent(t).should eq osc("t=e:x=4:y=#{cancelled ? 1 : 0}#{o}")
    end
  end

  describe "from another machine (t=k)" do
    b64 = ->(s : String) { Base64.strict_encode(s) }

    # A drag of *list* by a program on another machine, started.
    start = ->(list : String) do
      t = term
      t.feed(osc("t=o:x=1;1:0123"))
      t.drag_gesture(0, 0, 0, 0)
      t.feed(osc("t=o:o=1;text/uri-list"))
      t.feed(osc("t=p:x=0;#{b64.call(list)}"))
      t.feed(osc("t=P:x=-1"))
      t.drag_started(true)
      t.take_output
      t
    end

    it "copies the files, symlinks and directories and names the copies" do
      t = start.call("file:///far/a.txt\r\nfile:///far/d/\r\nhttps://x.org/\r\n")
      got = [] of Bytes?
      t.emulator.drag_request("text/uri-list") { |b| got << b }
      sent(t).should eq osc("t=k:x=1") + osc("t=k:x=2")
      got.should be_empty
      t.feed(osc("t=k:x=1:m=1;#{b64.call("hel")}"))
      t.feed(osc("t=k:x=1:m=1;#{b64.call("lo")}"))
      t.feed(osc("t=k:x=1:m=0"))
      t.feed(osc("t=k:x=2:X=7;#{b64.call("f\0link\0sub")}"))
      t.feed(osc("t=k:x=2:Y=7:y=1;#{b64.call("in d")}"))
      t.feed(osc("t=k:x=2:Y=7:y=2:X=1:T=1;#{b64.call("f")}"))
      t.feed(osc("t=k:x=2:Y=7:y=3:X=9;"))
      got.size.should eq 1
      lines = String.new(got[0].not_nil!).split("\r\n", remove_empty: true)
      lines.size.should eq 3
      lines[2].should eq "https://x.org/"
      a = URI.decode(URI.parse(lines[0]).path)
      d = URI.decode(URI.parse(lines[1]).path)
      lines[1].ends_with?('/').should be_true
      File.basename(a).should eq "a.txt"
      File.read(a).should eq "hello"
      File.read(File.join(d, "f")).should eq "in d"
      File.readlink(File.join(d, "link")).should eq "f"
      Dir.exists?(File.join(d, "sub")).should be_true
      FileUtils.rm_rf(File.dirname(File.dirname(a)))
    end

    it "asks nothing of a program on this machine" do
      t = term
      t.feed(osc("t=o:x=1"))
      t.drag_gesture(0, 0, 0, 0)
      t.feed(osc("t=o:o=1;text/uri-list"))
      t.feed(osc("t=p:x=0;#{b64.call("file:///here/a\r\n")}"))
      t.feed(osc("t=P:x=-1"))
      t.drag_started(true)
      t.take_output
      got = [] of Bytes?
      t.emulator.drag_request("text/uri-list") { |b| got << b }
      sent(t).should eq ""
      String.new(got[0].not_nil!).should eq "file:///here/a\r\n"
    end

    it "refuses names leaving their directory and entries sent twice" do
      {
        osc("t=k:x=1:X=7;#{b64.call("../evil")}"),
        osc("t=k:x=1:X=7;#{b64.call("a\0b")}") + osc("t=k:x=1:Y=7:y=1:X=1;#{b64.call("/tmp/x")}") +
          osc("t=k:x=1:Y=7:y=1;#{b64.call("x")}"),
      }.each do |bad|
        t = start.call("file:///far/a\r\n")
        got = [] of Bytes?
        t.emulator.drag_request("text/uri-list") { |b| got << b }
        t.take_output
        t.feed(bad)
        sent(t).should eq osc("t=E;EINVAL")
        got.should eq [nil]
      end
    end

    it "aborts when the program reports an error" do
      t = start.call("file:///far/a\r\n")
      got = [] of Bytes?
      t.emulator.drag_request("text/uri-list") { |b| got << b }
      t.feed(osc("t=E;EIO"))
      got.should eq [nil]
    end
  end

  it "refuses offers outside a gesture and data before the start" do
    t = term
    t.feed(osc("t=o:x=1"))
    reply(t, osc("t=o:o=1;text/plain")).should eq osc("t=E;EPERM")
    t.drag_gesture(0, 0, 0, 0)
    t.feed(osc("t=o:o=1;text/plain"))
    reply(t, osc("t=e:y=0;aGk=")).should eq osc("t=E;EINVAL")
    t.feed(osc("t=P:x=-1"))
    dnd_events(t).should be_empty
  end

  it "fails waiting requests when the program cancels" do
    t = term
    t.feed(osc("t=o:x=1"))
    t.drag_gesture(0, 0, 0, 0)
    t.feed(osc("t=o:o=1;text/plain"))
    t.feed(osc("t=P:x=-1"))
    t.drag_started(true)
    got = [] of Bytes?
    t.emulator.drag_request("text/plain") { |b| got << b }
    t.feed(osc("t=E:y=-1"))
    got.should eq [nil]
  end

  it "forgets drops and drags on reset" do
    t = term
    t.feed(osc("t=a"))
    t.feed(osc("t=o:x=1"))
    t.feed("\ec")
    t.accepts_drops?.should be_false
    t.offers_drags?.should be_false
  end
end
