require "./spec_helper"

private def key(t, k : VTUtil::Key? = nil, code = 0, mods = VTUtil::Mods::None, text = "",
                action = VTUtil::KeyAction::Press) : String
  t.take_output
  t.key(VTUtil::KeyEvent.new(k, code.to_u32, mods, action, text: text))
  String.new(t.take_output)
end

describe VTUtil::Emulator do
  it "pushes, sets, queries and pops kitty keyboard flags" do
    t = term
    reply(t, "\e[>1u\e[?u").should eq "\e[?1u"
    reply(t, "\e[=8;2u\e[?u").should eq "\e[?9u"
    reply(t, "\e[=1;3u\e[?u").should eq "\e[?8u"
    reply(t, "\e[<u\e[?u").should eq "\e[?0u"
  end

  it "keeps separate flags for the alternate screen" do
    t = term
    t.feed("\e[>1u\e[?1049h")
    t.keyboard_flags.none?.should be_true
    t.feed("\e[?1049l")
    t.keyboard_flags.disambiguate?.should be_true
  end

  it "disambiguates keys" do
    t = term
    t.feed("\e[>1u")
    key(t, code: 'a'.ord, text: "a").should eq "a"
    key(t, code: 'c'.ord, mods: VTUtil::Mods::Control, text: "c").should eq "\e[99;5u"
    key(t, VTUtil::Key::Escape).should eq "\e[27u"
    key(t, VTUtil::Key::Return).should eq "\r"
    key(t, VTUtil::Key::Up).should eq "\e[A"
    key(t, VTUtil::Key::F5, mods: VTUtil::Mods::Shift).should eq "\e[15;2~"
  end

  it "reports release events and all keys" do
    t = term
    t.feed("\e[>11u")
    key(t, code: 'a'.ord, text: "a").should eq "\e[97u"
    key(t, code: 'a'.ord, text: "a", action: VTUtil::KeyAction::Release).should eq "\e[97;1:3u"
    key(t, VTUtil::Key::LeftShift, mods: VTUtil::Mods::None).should eq "\e[57441;2u"
  end

  it "reports serials of keys sent as escape codes, all fields present" do
    t = term
    t.feed("\e[>33u")
    reply(t, "\e[?u").should eq "\e[?33u"
    key(t, code: 'a'.ord, text: "a").should eq "a"
    ctrl = key(t, code: 'c'.ord, mods: VTUtil::Mods::Control, text: "c")[/\A\e\[99;5;;(\d+)u\z/, 1].to_i
    up = key(t, VTUtil::Key::Up)[/\A\e\[1;1;;(\d+)A\z/, 1].to_i
    t.feed("\e[>59u")
    key(t, code: 'a'.ord, text: "a").should match /\A\e\[97;1;97;\d+u\z/
    key(t, code: 'a'.ord, text: "a", action: VTUtil::KeyAction::Release).should match /\A\e\[97;1:3;;\d+u\z/
    [ctrl, up].should_not contain 0
    up.should_not eq ctrl
  end

  it "sends modifyOtherKeys sequences" do
    t = term
    t.feed("\e[>4;2m")
    key(t, code: 'a'.ord, mods: VTUtil::Mods::Control, text: "a").should eq "\e[27;5;97~"
    key(t, VTUtil::Key::Return, mods: VTUtil::Mods::Shift).should eq "\e[27;2;13~"
    t.feed("\e[>4n")
    key(t, code: 'a'.ord, mods: VTUtil::Mods::Control, text: "a").should eq "\x01"
  end

  it "reports the modifyOtherKeys level (XTQMODKEYS)" do
    t = term
    reply(t, "\e[?4m").should eq "\e[>4;0m"
    reply(t, "\e[>4;2m\e[?4m").should eq "\e[>4;2m"
    reply(t, "\e[?1m").should eq ""
  end

  it "reports Alt sending ESC as always set (modes 1036, 1039)" do
    t = term
    reply(t, "\e[?1036$p").should eq "\e[?1036;3$y"
    reply(t, "\e[?1039l\e[?1039$p").should eq "\e[?1039;3$y"
  end
end
