require "base64"
require "./spec_helper"

# Feeds *t*'s capture to a fresh terminal of the same size and checks that it
# holds the same cells, history, cursor and capture.
private def round_trip(t : Rig) : Rig
  vt = t.capture
  copy = term(t.cols, t.rows)
  copy.feed(vt)
  copy.history_size.should eq t.history_size
  t.rows.times do |y|
    t.cols.times { |x| copy.cell(x, y).should eq t.cell(x, y) }
  end
  copy.cursor.should eq t.cursor
  copy.cursor_visible?.should eq t.cursor_visible?
  copy.cursor_style.should eq t.cursor_style
  copy.text.should eq t.text
  copy.html.should eq t.html
  copy.capture.should eq vt
  copy
end

# What shows each image placed on *t*'s screen.
private def placed(t : Rig) : Array(String)
  t.terminal.graphics.placements.map do |p|
    {p.cell, p.cols, p.rows, p.source, p.offset, p.z, p.contain?, p.layer, p.image.width,
     p.parent.try(&.cell), t.terminal.image_store.name_of?(p)}.inspect
  end
end

private def image(width = 2, height = 2, value = 200_u8) : VTUtil::Terminal::Image
  VTUtil::Terminal::Image.new(width, height, Bytes.new(width * height * 4, value))
end

describe "captures" do
  # spec/vt/fixtures/termutil.vt is what termutil 0.3 captured with state and
  # images: saved sessions of apps built on it.
  it "reads the captures termutil saved" do
    t = term(30, 10)
    t.feed(File.read("#{__DIR__}/fixtures/termutil.vt"))
    {t.title, t.history_size, t.cursor}.should eq({"the title", 36, {19, 2}})
    t.row_text(-36).should eq "$ ls"
    t.text.lines.last(4).should eq ["line 39 bold 漢字 link", "a long line that wraps over the edge of the screen and keeps on going", "marked", "$   true"]
    t.cell(0, -34).fg.should eq 1
    t.cell(7, -34).attr.bold?.should be_true
    t.cell(17, -34).link.try(&.uri).should eq "https://x.y/1"
    t.scroll_view(36)
    t.view_ref(0).flags.prompt?.should be_true
    t.scroll_to_bottom
    t.placements.size.should eq 1
    {t.keyboard_flags.value, t.mode?(VTUtil::Emulator::Mode::BracketedPaste), t.mode?(VTUtil::Terminal::Mode::CursorVisible)}.should eq({5, true, false})
  end

  it "round trips styles, colors and hyperlinks" do
    t = term(20, 4)
    t.feed("\e[1;3;4:3;58;5;9;38;5;196;48;2;10;20;30mstyled\e[0m plain\r\n")
    t.feed("\e[7;9;53mrev\e[0m \e]8;id=a;http://x\e\\link\e]8;;\e\\\r\n")
    t.feed("\e[44m\e[K\e[0mbg row")
    round_trip(t)
  end

  it "round trips wide characters, clusters and wraps" do
    t = term(5, 3)
    t.feed("abcd世界e\r\nab\u{1F468}‍\u{1F469}x\r\naé")
    t.feed("abcdefghijk")
    round_trip(t)
  end

  it "round trips history" do
    t = term(6, 3)
    20.times { |i| t.feed("\e[3#{i % 8}mline#{i}\r\n") }
    t.feed("\e[0mlast")
    round_trip(t)
    t.capture(history: false).should_not contain "line0"
  end

  it "round trips the cursor, its pending wrap, pen, visibility and shape" do
    t = term(5, 2)
    t.feed("abcde\e[5 q\e[?25l\e[32;41m")
    copy = round_trip(t)
    t.feed("x")
    copy.feed("x")
    copy.capture.should eq t.capture
  end

  it "round trips shell integration marks, line sizes and sized text" do
    t = term(10, 4)
    t.feed("\e]133;A\e\\$ ls\r\n\e]133;C\e\\out\r\n\e]133;D;2\e\\\e#6wide\r\n\e#3big\r\n")
    t.feed("\e]66;s=2;hi\a")
    round_trip(t)
    t.capture.should contain "\e]133;A\e\\"
  end

  it "round trips pieces of sized text" do
    t = term(10, 4)
    t.feed("\e]66;s=2:w=1:y=1:r=1;A\a-\e]66;s=3:w=1:x=1:c=2:y=1;B\a\r\n\e]66;w=2:c=1;猫\a")
    round_trip(t)
    t.capture.should contain "x=0:y=1:c=2:r=1;A"
  end

  it "round trips a wide character wrapping from the last column" do
    t = term(5, 2)
    t.feed("abcd世x")
    round_trip(t)
  end

  it "writes to an IO" do
    t = term(5, 1)
    t.feed("hi")
    io = IO::Memory.new
    t.capture(io)
    io.to_s.should eq t.capture
  end

  describe "with state" do
    it "recreates both screens, modes, keyboard flags and margins" do
      t = term(10, 5)
      t.feed("main\r\nscreen\e[?2004h\e[?1000h\e[>1u\e[?1049h\e[>3u\e[2;4r\e[?6h\e[2;3Halt")
      copy = term(10, 5)
      copy.feed(t.capture(state: true))
      copy.mode?(VTUtil::Terminal::Mode::AltScreen).should be_true
      copy.mode?(VTUtil::Emulator::Mode::BracketedPaste).should be_true
      copy.mode?(VTUtil::Terminal::Mode::Origin).should be_true
      copy.mouse_tracking?.should be_true
      copy.cursor.should eq t.cursor
      copy.margins.should eq t.margins
      copy.text.should eq t.text
      reply(copy, "\e[?u").should eq "\e[?3u"
      copy.feed("\e[?1049l")
      t.feed("\e[?1049l")
      copy.text.should eq t.text
      copy.cursor.should eq t.cursor
      reply(copy, "\e[?u").should eq "\e[?1u"
    end

    it "carries the titles" do
      t = term(10, 2)
      t.feed("\e]2;build: ok\a\e]1;icon\a")
      copy = term(10, 2)
      copy.feed(t.capture(state: true))
      copy.title.should eq "build: ok"
      copy.icon_title.should eq "icon"
    end

    it "matches the capture without state when nothing changed" do
      t = term(6, 2)
      t.feed("hi")
      t.capture(state: true).should eq t.capture
    end
  end

  describe "with images" do
    it "recreates images by id, their placements and those placed by the host" do
      t = term(10, 4)
      t.terminal.image_store.store(7, image, 3)
      frame = t.terminal.image_store.place(7, 1, at: {2, 1}, cols: 2, rows: 1, z: 5, offset: {1, 2})
      t.terminal.image_store.store(8, image(3, 1))
      t.terminal.image_store.place(8, 2, relative_to: frame, at: {-1, 1}, cursor: VTUtil::Terminal::ImageCursor::Stay)
      t.terminal.place_image(image(4, 4), at: {5, 2}, cols: 3, rows: 2, contain: true, layer: :below_text)
      t.feed("\e_Ga=p,U=1,q=2,i=8,p=4,c=2,r=1\e\\")
      capture = t.capture(images: true)
      copy = term(10, 4)
      copy.feed(capture)
      String.new(copy.take_output).should eq ""
      placed(copy).sort.should eq placed(t).sort
      copy.terminal.image_store.id_for_number?(3).should eq 7
      copy.terminal.image_store.virtual?(8, 4).should_not be_nil
      copy.capture(images: true).should eq capture
    end

    it "recreates the frames and animation of an image" do
      t = term(10, 4)
      t.feed("\e_Ga=t,q=2,i=5,f=32,s=1,v=1;#{Base64.strict_encode(Bytes[1, 2, 3, 255])}\e\\")
      t.feed("\e_Ga=f,q=2,i=5,z=90,f=32,s=1,v=1;#{Base64.strict_encode(Bytes[4, 5, 6, 255])}\e\\")
      t.feed("\e_Ga=a,q=2,i=5,s=3,v=4,c=2\e\\")
      copy = term(10, 4)
      copy.feed(t.capture(images: true))
      a = t.terminal.image_store[5]?.not_nil!
      b = copy.terminal.image_store[5]?.not_nil!
      {b.frame_count, b.frame(1), b.gap(1), b.current, b.playback, b.loops}.should eq(
        {a.frame_count, a.frame(1), a.gap(1), a.current, a.playback, a.loops})
    end

    it "keeps the palette indices of indexed images" do
      t = term(10, 4)
      t.feed("\e_Ga=T,q=2,i=5,f=16,s=2,v=1;#{Base64.strict_encode(Bytes[1, 255, 249, 9])}\e\\")
      t.feed("\e_Ga=t,q=2,i=6,f=8,s=1,v=1;#{Base64.strict_encode(Bytes[3])}\e\\")
      copy = term(10, 4)
      copy.feed(t.capture(images: true))
      copy.terminal.image_store[5]?.not_nil!.indexes.should eq Bytes[1, 255, 249, 9]
      copy.terminal.image_store[6]?.not_nil!.indexed_alpha?.should be_false
      copy.capture(images: true).should eq t.capture(images: true)
    end

    it "recreates the cells that show images placed virtually" do
      t = term(10, 4)
      t.terminal.image_store.store(9, image(16, 16))
      t.feed("\e_Ga=p,U=1,q=2,i=9,c=2,r=1\e\\\e[38;5;9m\u{10EEEE}\u{305}\u{305}\u{10EEEE}\u{305}\u{30D}\e[0m\r\nx")
      copy = term(10, 4)
      copy.feed(t.capture(images: true))
      String.new(copy.take_output).should eq ""
      copy.terminal.graphics.inline.size.should eq t.terminal.graphics.inline.size
      copy.terminal.graphics.inline.size.should eq 1
      2.times { |x| copy.cell(x, 0).should eq t.cell(x, 0) }
      copy.capture(images: true).should eq t.capture(images: true)
    end

    it "leaves images out without images" do
      t = term(10, 4)
      t.terminal.place_image(image, at: {1, 1})
      t.capture.should_not contain "\e_G"
    end
  end

  describe "colors" do
    it "carries the colors the program changed with state" do
      t = term(6, 2)
      t.feed("\e]4;3;rgb:11/22/33\a\e]11;#102030\a\e]5;0;rgb:aa/bb/cc\a")
      copy = term(6, 2)
      copy.feed(t.capture(state: true))
      copy.colors[3].should eq({0x11_u8, 0x22_u8, 0x33_u8})
      copy.colors.background.should eq({0x10_u8, 0x20_u8, 0x30_u8})
      copy.colors[VTUtil::Palette::SPECIAL_BOLD].should eq({0xaa_u8, 0xbb_u8, 0xcc_u8})
      copy.colors.changed?(4_u32).should be_nil
    end
  end

  describe "#save and #load" do
    it "puts back the size, text, history, state and images" do
      t = term(8, 3)
      12.times { |i| t.feed("\e[3#{i % 8}mrow #{i}\r\n") }
      t.feed("\e]2;saved\a\e[?2004h\e[>1u\e]4;1;rgb:01/02/03\a")
      t.terminal.image_store.store(4, image)
      t.terminal.image_store.place(4, 1, at: {1, 1})
      io = IO::Memory.new
      t.save(io)
      copy = term(20, 6)
      copy.feed("old text\e[?1049h")
      copy.load(io.rewind)
      {copy.cols, copy.rows}.should eq({8, 3})
      copy.text.should eq t.text
      copy.title.should eq "saved"
      copy.mode?(VTUtil::Emulator::Mode::BracketedPaste).should be_true
      copy.mode?(VTUtil::Terminal::Mode::AltScreen).should be_false
      copy.colors[1].should eq({1_u8, 2_u8, 3_u8})
      placed(copy).should eq placed(t)
      copy.capture(state: true, images: true).should eq t.capture(state: true, images: true)
    end

    it "refuses what it did not save" do
      t = term
      expect_raises(VTUtil::Emulator::SaveError, "not a saved terminal") { t.load(IO::Memory.new("hello")) }
      io = IO::Memory.new
      t.save(io)
      bytes = io.to_slice.dup
      bytes[13] = 0xff_u8
      expect_raises(VTUtil::Emulator::SaveError, /newer/) { t.load(IO::Memory.new(bytes)) }
      expect_raises(VTUtil::Emulator::SaveError, /cut short/) { t.load(IO::Memory.new(io.to_slice[0, 25])) }
    end
  end
end
