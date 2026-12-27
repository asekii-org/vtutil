require "./spec_helper"

# A layout with its checksum.
private def layout(body : String) : String
  "#{VTUtil::Tmux::Layout.checksum(body).to_s(16).rjust(4, '0')},#{body}"
end

describe "tmux control mode" do
  it "starts, lays out panes, routes output and ends" do
    t = term(80, 24)
    t.feed("\eP1000p%begin 1 1 0\n%end 1 1 0\n")
    session = t.tmux.not_nil!
    String.new(t.take_output).should contain("list-windows")
    t.feed("%begin 2 2 1\n%end 2 2 1\n")
    t.feed("%begin 3 3 1\n@1 1 0 #{layout("80x24,0,0{40x24,0,0,1,39x24,41,0,2}")} sh\n%end 3 3 1\n")
    session.windows.map(&.panes).should eq [[1, 2]]
    session.pane(2).not_nil!.cols.should eq 39
    # The current window, three reads of each new pane, the active pane.
    t.feed(("%begin 9 9 1\n%end 9 9 1\n" * 8))
    t.feed("%output %1 hello\\015\\012world\n")
    pane = session.pane(1).not_nil!
    pane.terminal.row_text(0).should eq "hello"
    pane.terminal.row_text(1).should eq "world"
    t.feed("%exit\n\e\\")
    t.tmux.should be_nil
  end

  it "tells the host when it starts, changes and ends" do
    t = term(80, 24)
    seen = [] of VTUtil::TmuxEvent
    t.emulator.on_tmux { |e| seen << e }
    t.feed("\eP1000p%begin 1 1 0\n%end 1 1 0\n")
    t.feed("%begin 2 2 1\n%end 2 2 1\n")
    t.feed("%begin 3 3 1\n@1 1 0 #{layout("80x24,0,0,1")} sh\n%end 3 3 1\n")
    t.feed("%exit\n\e\\")
    seen.first.should eq VTUtil::TmuxEvent::Started
    seen.should contain VTUtil::TmuxEvent::Changed
    seen.last.should eq VTUtil::TmuxEvent::Ended
  end

  it "answers a pane's queries through send-keys" do
    t = term(80, 24)
    t.feed("\eP1000p%begin 1 1 0\n%end 1 1 0\n")
    t.feed("%begin 2 2 1\n%end 2 2 1\n")
    t.feed("%begin 3 3 1\n@1 1 0 #{layout("80x24,0,0,4")} sh\n%end 3 3 1\n")
    t.feed(("%begin 9 9 1\n%end 9 9 1\n" * 6))
    t.take_output
    t.feed("%output %4 \\033[6n\n")
    String.new(t.take_output).should eq "send-keys -H -t %4 1b 5b 31 3b 31 52\n"
  end

  it "skips the replies to commands tmux started with" do
    t = term(80, 24)
    t.feed("\eP1000p%begin 1 1 0\n%end 1 1 0\n%begin 1 2 0\n%end 1 2 0\n")
    session = t.tmux.not_nil!
    t.feed("%begin 2 3 1\n%end 2 3 1\n")
    t.feed("%begin 3 4 1\n@1 1 0 #{layout("80x24,0,0,1")} sh\n%end 3 4 1\n")
    session.windows.map(&.panes).should eq [[1]]
  end

  it "tells tmux the terminal's new size" do
    t = term(80, 24)
    t.feed("\eP1000p%begin 1 1 0\n%end 1 1 0\n")
    t.take_output
    t.resize(60, 20)
    String.new(t.take_output).should contain "refresh-client -C 60,20\n"
  end

  it "sends keys to a pane as hex" do
    t = term(80, 24)
    t.feed("\eP1000p%begin 1 1 0\n%end 1 1 0\n")
    t.take_output
    t.emulator.tmux.not_nil!.send_keys(3, "a\r".to_slice)
    String.new(t.take_output).should eq "send-keys -H -t %3 61 0d\n"
  end

  it "parses and checks layouts" do
    l = VTUtil::Tmux::Layout.parse?(layout("80x24,0,0{40x24,0,0,1,39x24,41,0,2}")).not_nil!
    l.panes.should eq [1, 2]
    l.horizontal?.should be_true
    VTUtil::Tmux::Layout.parse?("0000,80x24,0,0,1").should be_nil
  end
end
