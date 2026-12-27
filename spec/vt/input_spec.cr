require "./spec_helper"

private def key(t, k : VTUtil::Key? = nil, code = 0, mods = VTUtil::Mods::None, text = "") : String
  t.take_output
  t.key(VTUtil::KeyEvent.new(k, code.to_u32, mods, text: text))
  String.new(t.take_output)
end

describe VTUtil::Emulator do
  it "sends cursor keys in normal, application and VT52 mode" do
    t = term
    key(t, VTUtil::Key::Up).should eq "\e[A"
    t.feed("\e[?1h")
    key(t, VTUtil::Key::Up).should eq "\eOA"
    key(t, VTUtil::Key::Left, mods: VTUtil::Mods::Control).should eq "\e[1;5D"
    t.feed("\e[?2l")
    key(t, VTUtil::Key::Up).should eq "\eA"
  end

  it "sends function and editing keys" do
    t = term
    key(t, VTUtil::Key::F1).should eq "\eOP"
    key(t, VTUtil::Key::F5).should eq "\e[15~"
    key(t, VTUtil::Key::F12, mods: VTUtil::Mods::Shift).should eq "\e[24;2~"
    key(t, VTUtil::Key::Delete).should eq "\e[3~"
    key(t, VTUtil::Key::PageDown).should eq "\e[6~"
  end

  it "sends the keypad in numeric and application mode" do
    t = term
    key(t, VTUtil::Key::KP5).should eq "5"
    t.feed("\e=")
    key(t, VTUtil::Key::KP5).should eq "\eOu"
    key(t, VTUtil::Key::KPEnter).should eq "\eOM"
  end

  it "sends Return, Backspace, Tab and Escape" do
    t = term
    key(t, VTUtil::Key::Return).should eq "\r"
    t.feed("\e[20h")
    key(t, VTUtil::Key::Return).should eq "\r\n"
    key(t, VTUtil::Key::Backspace).should eq "\x7f"
    t.feed("\e[?67h")
    key(t, VTUtil::Key::Backspace).should eq "\b"
    key(t, VTUtil::Key::Tab, mods: VTUtil::Mods::Shift).should eq "\e[Z"
    key(t, VTUtil::Key::Escape, mods: VTUtil::Mods::Alt).should eq "\e\e"
  end

  it "sends control characters and Alt as ESC" do
    t = term
    key(t, code: 'c'.ord, mods: VTUtil::Mods::Control, text: "c").should eq "\x03"
    key(t, code: 'x'.ord, mods: VTUtil::Mods::Alt, text: "x").should eq "\ex"
    key(t, code: 'é'.ord, text: "é").should eq "é"
  end

  it "sends user-defined keys on shifted F6-F20" do
    t = term
    t.feed("\eP1;1|17/6869\e\\")
    key(t, VTUtil::Key::F6, mods: VTUtil::Mods::Shift).should eq "hi"
    key(t, VTUtil::Key::F6).should eq "\e[17~"
  end

  it "drops input while the keyboard is locked" do
    t = term
    t.feed("\e[2h")
    key(t, code: 'a'.ord, text: "a").should eq ""
  end

  it "echoes locally with send/receive mode reset" do
    t = term
    t.feed("\e[12l")
    t.text("hi")
    t.row_text(0).should eq "hi"
  end

  it "brackets pastes" do
    t = term
    t.paste("a\nb")
    String.new(t.take_output).should eq "a\rb"
    t.feed("\e[?2004h")
    t.paste("x")
    String.new(t.take_output).should eq "\e[200~x\e[201~"
  end

  it "reports focus" do
    t = term
    t.focused = true
    t.output?.should be_false
    t.feed("\e[?1004h")
    t.focused = false
    String.new(t.take_output).should eq "\e[O"
  end

  it "reports the mouse in the modes asked for" do
    t = term
    t.mouse(VTUtil::Emulator::MouseAction::Press, 1, 2, 3).should be_false
    t.feed("\e[?1000h\e[?1006h")
    t.mouse(VTUtil::Emulator::MouseAction::Press, 1, 2, 3, VTUtil::Mods::Control)
    t.mouse(VTUtil::Emulator::MouseAction::Release, 1, 2, 3)
    t.mouse(VTUtil::Emulator::MouseAction::Motion, 0, 2, 3).should be_false
    String.new(t.take_output).should eq "\e[<16;3;4M\e[<0;3;4m"
    t.feed("\e[?1006l\e[?1002h")
    t.mouse(VTUtil::Emulator::MouseAction::Motion, 1, 0, 0, held: true)
    t.mouse_scroll(0, 0, 0.0, -1.0)
    String.new(t.take_output).should eq "\e[M@!!\e[M`!!"
  end

  it "sends the wheel as cursor keys on the alternate screen (1007)" do
    t = term
    t.mouse_scroll(0, 0, 0.0, 2.0).should be_false
    t.feed("\e[?1049h\e[?1h")
    t.mouse_scroll(0, 0, 0.0, 2.0).should be_true
    t.mouse_scroll(0, 0, 0.0, -0.5).should be_true
    t.mouse_scroll(0, 0, 0.0, -0.5).should be_true
    String.new(t.take_output).should eq "\eOB\eOB\eOA"
    t.feed("\e[?1007l")
    t.mouse_scroll(0, 0, 0.0, 1.0).should be_false
  end

  it "reports motion only when the pointer reaches another cell" do
    t = term
    t.feed("\e[?1002h\e[?1006h")
    t.mouse(VTUtil::Emulator::MouseAction::Press, 1, 2, 3)
    t.mouse(VTUtil::Emulator::MouseAction::Motion, 1, 2, 3, held: true).should be_false
    t.mouse(VTUtil::Emulator::MouseAction::Motion, 1, 3, 3, held: true).should be_true
    t.mouse(VTUtil::Emulator::MouseAction::Motion, 1, 3, 3, held: true).should be_false
    t.mouse(VTUtil::Emulator::MouseAction::Release, 1, 3, 3)
    String.new(t.take_output).should eq "\e[<0;3;4M\e[<32;4;4M\e[<0;4;4m"
    t.feed("\e[?1016h")
    t.mouse(VTUtil::Emulator::MouseAction::Press, 1, 3, 3, pixel: {30, 60})
    t.mouse(VTUtil::Emulator::MouseAction::Motion, 1, 3, 3, held: true, pixel: {31, 60}).should be_true
  end
end
