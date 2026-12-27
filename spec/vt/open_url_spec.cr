require "./spec_helper"

private alias Press = VTUtil::KeyAction

# A rig that opens URLs, focused, keeping what it opened.
private def opener(opened : Array(VTUtil::OpenUrl), **options) : Rig
  t = term(**options, open_urls: true)
  t.emulator.focused = true
  t.emulator.on_open_url { |request| opened << request; true }
  t.feed("\e[>33u")
  t
end

# Presses a key and returns the serial of its report.
private def press(t : Rig) : String
  t.take_output
  t.key(VTUtil::KeyEvent.new(nil, 'c'.ord.to_u32, VTUtil::Mods::Control, Press::Press, text: "c"))
  String.new(t.take_output)[/\A\e\[99;5;;(\d+)u\z/, 1]
end

private def request(serial : String, url : String, extra = "") : String
  "\e]5525;i=r1:s=#{serial}#{extra};#{Base64.strict_encode(url)}\e\\"
end

describe "opening URLs (OSC 5525)" do
  it "answers support queries" do
    reply(term, "\e]5525;i=a1:p=?\e\\").should eq "\e]5525;i=a1:p=?;k=m,s,t\e\\"
    reply(term, "\e]5525;i=a1:p=x\a").should eq "\e]5525;i=a1:e=ENOTSUP\a"
  end

  it "ignores bad ids and malformed metadata" do
    reply(term, "\e]5525;i=a b:s=1;eA==\e\\").should eq ""
    reply(term, "\e]5525;s=1;eA==\e\\").should eq ""
    reply(term, "\e]5525;i=a:s=1:junk;eA==\e\\").should eq ""
  end

  it "refuses invalid requests" do
    opened = [] of VTUtil::OpenUrl
    t = opener(opened)
    serial = press(t)
    reply(t, "\e]5525;i=r1;#{Base64.strict_encode("https://x")}\e\\").should eq "\e]5525;i=r1:e=EINVAL\e\\"
    reply(t, request("12345678901", "https://x")).should eq "\e]5525;i=r1:e=EINVAL\e\\"
    reply(t, request(serial, "no scheme")).should eq "\e]5525;i=r1:e=EINVAL\e\\"
    reply(t, request(serial, "https://x/\n")).should eq "\e]5525;i=r1:e=EINVAL\e\\"
    reply(t, request(serial, "https://#{"x" * 8192}")).should eq "\e]5525;i=r1:e=EINVAL\e\\"
    reply(t, "\e]5525;i=r1:s=#{serial};aHR0cHM6Ly94-\e\\").should eq "\e]5525;i=r1:e=EINVAL\e\\"
    reply(t, request(serial, "https://x", ":t=!!")).should eq "\e]5525;i=r1:e=EINVAL\e\\"
    opened.should be_empty
    reply(t, request(serial, "https://x")).should eq "\e]5525;i=r1;ok\e\\"
  end

  it "opens a URL for a recent key press, once" do
    opened = [] of VTUtil::OpenUrl
    t = opener(opened)
    serial = press(t)
    reply(t, request(serial, "https://example.org", ":t=#{Base64.strict_encode("docs")}")).should eq "\e]5525;i=r1;ok\e\\"
    opened.should eq [VTUtil::OpenUrl.new("https://example.org", "docs")]
    reply(t, request(serial, "https://example.org")).should eq "\e]5525;i=r1:e=ENOINPUT\e\\"
  end

  it "uses up earlier serials, and forgets all for an unknown one" do
    opened = [] of VTUtil::OpenUrl
    t = opener(opened)
    first, second, third = press(t), press(t), press(t)
    reply(t, request(second, "https://x")).should eq "\e]5525;i=r1;ok\e\\"
    reply(t, request(first, "https://x")).should eq "\e]5525;i=r1:e=ENOINPUT\e\\"
    reply(t, request(third, "https://x")).should eq "\e]5525;i=r1:e=ENOINPUT\e\\"
    opened.size.should eq 1
  end

  it "takes the serials of mouse presses and releases" do
    opened = [] of VTUtil::OpenUrl
    t = opener(opened)
    t.feed("\e[?1000h\e[?5523h")
    t.take_output
    t.mouse(VTUtil::Emulator::MouseAction::Press, 1, 0, 0)
    t.mouse(VTUtil::Emulator::MouseAction::Release, 1, 0, 0)
    serials = String.new(t.take_output).scan(/\e\[>[12]:(\d+);/).map(&.[1])
    serials.size.should eq 2
    reply(t, request(serials[1], "https://x")).should eq "\e]5525;i=r1;ok\e\\"
  end

  it "refuses when turned off, unfocused or without input" do
    t = term
    t.emulator.focused = true
    t.emulator.on_open_url { true }
    reply(t, request("1", "https://x")).should eq "\e]5525;i=r1:e=EDISABLED\e\\"
    opened = [] of VTUtil::OpenUrl
    t = opener(opened)
    serial = press(t)
    t.emulator.focused = false
    reply(t, request(serial, "https://x")).should eq "\e]5525;i=r1:e=ENOTFOCUSED\e\\"
    t.emulator.focused = true
    reply(t, request(serial, "https://x")).should eq "\e]5525;i=r1;ok\e\\"
    reply(t, request("7", "https://x")).should eq "\e]5525;i=r1:e=ENOINPUT\e\\"
    t.emulator.on_open_url { false }
    reply(t, request(press(t), "https://x")).should eq "\e]5525;i=r1:e=EDISABLED\e\\"
  end

  it "tells files of other machines apart" do
    opened = [] of VTUtil::OpenUrl
    t = opener(opened)
    own = System.hostname
    reply(t, request(press(t), "file://#{own}/tmp/a"))
    reply(t, request(press(t), "file:///tmp/a"))
    reply(t, request(press(t), "FILE://elsewhere/tmp/a"))
    reply(t, request(press(t), "file://#{own}/tmp/a", ":m=#{Base64.strict_encode("1:other")}"))
    reply(t, request(press(t), "https://elsewhere/"))
    opened.map(&.remote).should eq [false, true, true, true, false]
  end
end
