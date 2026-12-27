require "spec"
require "../../src/vtutil/term"

private alias Terminal = VTUtil::Terminal
private alias Event = VTUtil::Terminal::Event
private alias Color = VTUtil::Color

private def rows(term : Terminal) : Array(String)
  (0...term.rows).map { |y| term.row_text(y) }
end

private def filled(cols = 6, rows = 4) : Terminal
  term = Terminal.new(cols, rows)
  term.write((0...rows).join('\n') { |y| ('a' + y).to_s * cols })
  term
end

private def image(width = 16, height = 32) : Terminal::Image
  Terminal::Image.new(width, height, Bytes.new(width * height * 4, 255_u8))
end

describe Terminal do
  describe "writing" do
    it "writes text, controls and wide characters" do
      term = Terminal.new(10, 3)
      term.write("ab\tc\r\n漢é\b")
      term.row_text(0).should eq "ab      c"
      term.row_text(1).should eq "漢é"
      term.cursor.should eq({2, 1})
      term.cell(0, 1).attr.wide?.should be_true
    end

    it "does not run escape sequences" do
      term = Terminal.new(20, 1)
      term.write("a\e[31mb")
      term.row_text(0).should eq "a[31mb"
      term.cell(5, 0).fg.should eq VTUtil::Palette::FOREGROUND
    end

    it "moves straight down without Newline" do
      term = Terminal.new(10, 3)
      term.set_mode(:newline, false)
      term.write("ab\nc")
      rows(term).should eq ["ab", "  c", ""]
    end

    it "keeps rows that scroll out as history" do
      term = Terminal.new(5, 2)
      term.write("1\n2\n3")
      rows(term).should eq ["2", "3"]
      term.row_text(-1).should eq "1"
      term.history_size.should eq 1
      term.line_count.should eq 3
      term.compact
      term.text.should eq "1\n2\n3"
      expect_raises(IndexError) { term.row_text(-2) }
    end

    it "joins wrapped rows in #text" do
      term = Terminal.new(4, 3)
      term.write("abcdef")
      rows(term).should eq ["abcd", "ef", ""]
      term.text.should eq "abcdef"
    end

    it "draws pieces of scaled characters" do
      term = Terminal.new(6, 3)
      term.write_sized("A", scale: 2, width: 1, part: {0, 0, 2, 1})
      term.move_to(0, 1)
      term.write_sized("A", scale: 2, width: 1, part: {0, 1, 2, 1})
      term.text.should eq "A"
      [{0, 0}, {1, 0}, {0, 1}, {1, 1}].map { |(x, y)| m = term.cell(x, y).multicell.not_nil!; {m.dx, m.dy} }
        .should eq [{0, 0}, {1, 0}, {0, 1}, {1, 1}]
      # The same piece drawn again changes nothing; another one erases the
      # character it covers, whole.
      term.move_to(0, 1)
      term.write_sized("A", scale: 2, width: 1, part: {0, 1, 2, 1})
      term.cell(0, 0).multicell.should_not be_nil
      term.move_to(1, 1)
      term.write_sized("B", scale: 2, width: 1, part: {1, 1, 1, 1})
      term.cell(0, 0).multicell.should be_nil
      term.cell(0, 1).multicell.should be_nil
      term.cell(1, 1).multicell.not_nil!.part.should eq({1, 1, 1, 1})
      term.text.should eq "\n B"
    end

    it "returns the text of a range in #text" do
      term = Terminal.new(4, 3)
      term.write("0\nabcdef\ngh")
      rows(term).should eq ["abcd", "ef", "gh"]
      term.text({1, 0}, {0, 1}).should eq "bcde"
      term.text({0, 1}, {1, 0}).should eq "bcde"
      term.text({2, 1}, {1, 2}).should eq "\ngh"
      term.text({0, -1}, {9, 0}).should eq "0\nabcd"
      term.text({2, 0}, {2, 0}).should eq "c"
      term.text({0, -9}, {0, 0}).should eq "0\na"
      term.text({0, 2}, {9, 9}).should eq "gh"
    end

    it "writes with a pen and puts the old one back" do
      term = Terminal.new(10, 1)
      term.write("x", Terminal::Pen.new(fg: 1, bg: "#102030", bold: true, underline: :curly, underline_color: 4, overline: true))
      term.write("y")
      cell = term.cell(0, 0)
      cell.fg.should eq 1
      cell.bg.should eq Color.hex("102030").value
      cell.ul_color.should eq 4
      cell.overline.should be_true
      cell.attr.bold?.should be_true
      cell.attr.underline_style.curly?.should be_true
      term.cell(1, 0).attr.should eq VTUtil::Attr::None
    end

    it "changes, saves and restores pens" do
      pen = Terminal::Pen.new(fg: 2, italic: true)
      pen.with(bold: true).should eq Terminal::Pen.new(fg: 2, italic: true, bold: true)
      pen.with(fg: 3).italic?.should be_true
      term = Terminal.new
      term.pen = pen
      term.push_pen
      term.pen = Terminal::Pen::DEFAULT
      term.pop_pen
      term.pen.should eq pen
      expect_raises(ArgumentError) { Terminal::Pen.new(fg: 256) }
    end

    it "saves and restores parts of pens" do
      term = Terminal.new
      term.pen = Terminal::Pen.new(fg: 2, bg: 3, bold: true, italic: true)
      term.push_pen(Terminal::PenParts::Bold | Terminal::PenParts::Foreground)
      term.pen = Terminal::Pen.new(fg: 4, bg: 5, underline: :curly)
      term.pop_pen
      term.pen.should eq Terminal::Pen.new(fg: 2, bg: 5, bold: true, underline: :curly)
      term.pop_pen
      term.pen.should eq Terminal::Pen.new(fg: 2, bg: 5, bold: true, underline: :curly)
    end

    it "writes hyperlinks" do
      term = Terminal.new(10, 1)
      term.link("https://example.org", "a") { |t| t.write("x") }
      term.write("y")
      term.link = "file:///b"
      term.write("z")
      term.link = nil
      term.write("!")
      term.cell(0, 0).link.try(&.uri).should eq "https://example.org"
      term.cell(0, 0).link.try(&.id).should eq "a"
      term.cell(1, 0).link.should be_nil
      term.cell(2, 0).link.try(&.uri).should eq "file:///b"
      term.cell(3, 0).link.should be_nil
    end

    it "writes sized text" do
      term = Terminal.new(10, 3)
      term.write_sized("Hi", scale: 2, fraction: {1, 2}, valign: :center)
      block = term.cell(0, 0).multicell.not_nil!
      {block.scale, block.num, block.den, block.valign}.should eq({2, 1, 2, 2})
      term.cell(1, 1).multicell.not_nil!.dy.should eq 1
      term.cursor.should eq({4, 0})
    end

    it "writes single characters" do
      term = Terminal.new(5, 2)
      term.write('a')
      term.write('\n')
      term.write('漢')
      rows(term).should eq ["a", "漢"]
    end

    it "writes ASCII bytes and tells when the next character wraps" do
      term = Terminal.new(3, 2)
      term.write_ascii("abc".to_slice)
      term.wrap_pending?.should be_true
      term.link = VTUtil::Link.new("id", "x:y")
      term.write_ascii("d".to_slice)
      rows(term).should eq ["abc", "d"]
      term.cell(0, 1).link.try(&.id).should eq "id"
      term.wrap_pending?.should be_false
    end

    it "repeats the last character" do
      term = Terminal.new(10, 1)
      term.write("a")
      term.repeat(3)
      term.row_text(0).should eq "aaaa"
    end

    it "maps character sets" do
      term = Terminal.new(10, 1)
      term.designate(0, :dec_special)
      term.write("qx")
      term.designate(0, :ascii)
      term.designate(2, :dec_special)
      term.single_shift(2)
      term.write("qq")
      term.row_text(0).should eq "─│─q"
    end
  end

  describe "the cursor" do
    it "moves and stops at the edges" do
      term = Terminal.new(10, 5)
      term.move_to(99, 2)
      term.cursor.should eq({9, 2})
      term.cursor_back(3)
      term.cursor_up
      term.cursor.should eq({6, 1})
      term.column = 2
      term.row = 4
      term.cursor_forward
      term.cursor_down
      term.cursor.should eq({3, 4})
      term.previous_line(2)
      term.cursor.should eq({0, 2})
      term.next_line
      term.cursor.should eq({0, 3})
      term.reverse_index
      term.index
      term.newline
      term.cursor.should eq({0, 4})
      term.forward_index
      term.back_index
      term.backspace
      term.cursor.should eq({0, 4})
    end

    it "counts from the margins in origin mode" do
      term = Terminal.new(10, 6)
      term.set_margins(2, 4)
      term.set_mode(:origin)
      term.cursor.should eq({0, 2})
      term.move_to(1, 9)
      term.cursor.should eq({1, 4})
    end

    it "uses tab stops" do
      term = Terminal.new(20, 1)
      term.clear_tabs
      term.column = 5
      term.set_tab
      term.carriage_return
      term.tab
      term.cursor.should eq({5, 0})
      term.tab_stops.should eq [5]
      term.tab_stops = [3, 9]
      term.back_tab
      term.cursor.should eq({3, 0})
      term.clear_tab
      term.tab_stops.should eq [9]
      term.reset_tabs(4)
      term.tab_stops.should eq [4, 8, 12, 16]
    end

    it "saves its place and pen" do
      term = Terminal.new
      term.move_to(4, 3)
      term.pen = Terminal::Pen.new(bold: true)
      term.save_cursor
      term.move_to(0, 0)
      term.pen = Terminal::Pen::DEFAULT
      term.restore_cursor
      term.cursor.should eq({4, 3})
      term.pen.bold?.should be_true
      term.cursor_style = :blinking_bar
      term.cursor_style.blinking?.should be_true
    end
  end

  describe "editing" do
    it "inserts, deletes and erases cells and rows" do
      term = filled
      term.move_to(1, 0)
      term.insert_chars(2)
      term.row_text(0).should eq "a  aaa"
      term.delete_chars(2)
      term.row_text(0).should eq "aaaa"
      term.erase_chars(1)
      term.row_text(0).should eq "a aa"
      term.move_to(0, 1)
      term.insert_lines
      rows(term).should eq ["a aa", "", "bbbbbb", "cccccc"]
      term.delete_lines(2)
      rows(term).should eq ["a aa", "cccccc", "", ""]
    end

    it "erases parts of rows and the screen" do
      term = filled
      term.move_to(2, 1)
      term.erase_line
      term.row_text(1).should eq "bb"
      term.erase_display(:to_start)
      rows(term).should eq ["", "", "cccccc", "dddddd"]
      term.erase_display(:all)
      rows(term).should eq ["", "", "", ""]
    end

    it "spares protected text" do
      term = Terminal.new(10, 1)
      term.protected = true
      term.write("ab")
      term.protected = false
      term.write("cd")
      term.erase_line(:all, selective: true)
      term.row_text(0).should eq "ab"
      term.erase_rect(Terminal::Rect.new(0, 0, 10, 1), selective: true)
      term.row_text(0).should eq "ab"
    end

    it "scrolls inside the margins" do
      term = filled
      term.set_margins(1, 2)
      term.margins.should eq({1, 2})
      term.scroll_up
      rows(term).should eq ["aaaaaa", "cccccc", "", "dddddd"]
      term.scroll_down
      rows(term).should eq ["aaaaaa", "", "cccccc", "dddddd"]
      term.reset_margins
      term.set_side_margins(2, 3)
      term.side_margins.should eq({2, 3})
      term.scroll_left
      term.row_text(0).should eq "aaa aa"
      term.scroll_right
      term.row_text(0).should eq "aa aaa"
      term.move_to(2, 0)
      term.insert_columns
      term.delete_columns
      term.row_text(3).should eq "dd  dd"
    end

    it "moves the screen into the history and back" do
      term = filled(6, 2)
      term.scroll_out
      rows(term).should eq ["", ""]
      term.history_size.should eq 2
      term.scroll_down(1, from_history: true)
      term.row_text(0).should eq "bbbbbb"
      term.clear_history
      term.history_size.should eq 0
    end

    it "fills, copies and changes rectangles" do
      term = Terminal.new(6, 4)
      term.fill_rect('x', Terminal::Rect.new(1, 1, 2, 2))
      rows(term).should eq ["", " xx", " xx", ""]
      term.copy_rect(Terminal::Rect.new(1, 1, 2, 1), 4, 0)
      term.row_text(0).should eq "    xx"
      term.erase_rect(Terminal::Rect.new(1, 1, 1, 2))
      term.row_text(1).should eq "  x"
      term.change_attributes(Terminal::Rect.new(2, 1, 1, 1), set: VTUtil::Attr::Bold | VTUtil::Attr::Underline)
      term.cell(2, 1).attr.bold?.should be_true
      term.cell(2, 1).attr.underline_style.single?.should be_true
      term.cell(2, 2).attr.bold?.should be_false
      term.reverse_attributes(Terminal::Rect.new(2, 1, 1, 2), VTUtil::Attr::Bold)
      term.cell(2, 1).attr.bold?.should be_false
      term.cell(2, 2).attr.bold?.should be_true
    end

    it "changes attributes along the text" do
      term = filled(4, 3)
      term.stream_attributes = true
      term.stream_attributes?.should be_true
      term.change_attributes(Terminal::Rect.new(2, 0, 1, 2), set: VTUtil::Attr::Reverse)
      term.cell(3, 0).attr.reverse?.should be_true
      term.cell(0, 1).attr.reverse?.should be_true
      term.cell(1, 0).attr.reverse?.should be_false
      term.cell(3, 1).attr.reverse?.should be_false
    end

    it "sizes rows" do
      term = Terminal.new(10, 2)
      term.write("abcdefgh")
      term.line_size = :double_width
      term.line_size.double_width?.should be_true
      term.row_text(0).should eq "abcde"
      term.alignment_test
      term.row_text(1).should eq "EEEEEEEEEE"
    end
  end

  describe "screens" do
    it "goes to the alternate screen and back" do
      term = filled
      term.move_to(3, 2)
      term.alternate_screen = true
      rows(term).should eq ["", "", "", ""]
      term.move_to(0, 0)
      term.write("alt")
      term.place_image(image)
      term.alternate_screen = false
      rows(term).first.should eq "aaaaaa"
      term.cursor.should eq({3, 2})
      term.graphics.placements.should be_empty
    end

    it "switches screens without touching the cursor and the text" do
      term = filled
      term.switch_screen(true)
      term.cursor.should eq({5, 3})
      term.move_to(0, 0)
      term.write("alt")
      term.switch_screen(false)
      term.cursor.should eq({3, 0})
      term.switch_screen(true)
      term.row_text(0).should eq "alt"
      term.switch_screen(false, clear: true)
      term.switch_screen(true)
      term.row_text(0).should eq ""
    end

    it "saves and restores modes" do
      term = Terminal.new
      term.save_modes
      term.set_mode(:insert)
      term.set_mode(:autowrap, false)
      term.restore_modes(:autowrap)
      term.mode?(:autowrap).should be_true
      term.mode?(:insert).should be_true
      term.restore_modes
      term.mode?(:insert).should be_false
    end

    it "writes on several pages" do
      term = Terminal.new(5, 2, Terminal::Options.new(pages: 2))
      term.write("one")
      term.go_to_page(1, home: true)
      term.write("two")
      term.row_text(0).should eq "two"
      term.copy_rect(Terminal::Rect.new(0, 0, 3, 1), 0, 1, from_page: 0)
      term.row_text(1).should eq "one"
      term.go_to_page(9)
      term.page.should eq 1
      term.show_page(0)
      term.shown_page.should eq 0
      term.cursor_visible?.should be_false
    end

    it "keeps a status line below the screen" do
      term = Terminal.new(10, 4)
      term.write("text")
      term.write_status(&.write("ready"))
      term.write("!")
      term.rows.should eq 3
      term.size.should eq({10, 4})
      term.status_text.should eq "ready"
      term.row_text(0).should eq "text!"
      term.status_line = :none
      term.rows.should eq 4
    end

    it "writes on the status line until told otherwise" do
      term = Terminal.new(10, 4)
      term.on_status_line = true
      term.on_status_line?.should be_false
      term.status_line = :writable
      term.on_status_line = true
      term.write("low")
      term.on_status_line = false
      term.write("high")
      {term.status_text, term.row_text(0)}.should eq({"low", "high"})
    end

    it "rewraps text when it resizes" do
      term = Terminal.new(6, 3)
      sizes = [] of {Int32, Int32}
      term.on(Event::Resized) { |ev| sizes << {ev.cols, ev.rows} }
      term.write("abcdef")
      term.resize(3, 3)
      rows(term).should eq ["abc", "def", ""]
      sizes.should eq [{3, 3}]
    end

    it "scrolls its view through the history" do
      term = Terminal.new(5, 2)
      term.write((1..9).join('\n'))
      term.scroll_view(3)
      term.view_offset.should eq 3
      term.cursor_visible?.should be_false
      term.scroll_view(100)
      term.view_offset.should eq 7
      term.scroll_to_bottom
      term.view_offset.should eq 0
    end

    it "resets" do
      term = filled
      term.title = "t"
      term.app_id = "org.example.app"
      term.colors[1] = "#123456"
      term.set_margins(1, 2)
      term.place_image(image)
      term.soft_reset
      term.margins.should eq({0, 3})
      term.row_text(0).should_not be_empty
      term.reset
      rows(term).should eq ["", "", "", ""]
      term.title.should be_empty
      term.app_id.should be_empty
      term.placements.should be_empty
      term.colors.changed?(1_u32).should be_nil
    end
  end

  describe "marks" do
    it "finds prompts, marks and output" do
      term = Terminal.new(10, 3)
      finished = [] of Event::CommandFinished
      term.on(Event::CommandFinished) { |ev| finished << ev }
      started = [] of Event::CommandStarted
      term.on(Event::CommandStarted) { |ev| started << ev }
      term.mark_prompt
      term.write("$ ls\n")
      term.mark_output("ls")
      term.write("a\nb\n")
      term.mark_command_finished(1)
      term.mark_prompt
      term.write("$ ")
      term.last_command_output.should eq "a\nb"
      started.should eq [Event::CommandStarted.new("ls")]
      finished.should eq [Event::CommandFinished.new(1, "ls")]
      term.write("\n\n\n")
      term.scroll_to_prompt(-2).should be_true
      term.view_offset.should eq term.history_size
      term.scroll_to_prompt(-1).should be_false
      term.set_mark
      term.scroll_to_mark(1).should be_true
    end
  end

  describe "images" do
    it "places, moves and removes images" do
      term = Terminal.new(10, 6)
      placed = term.place_image(image(16, 32))
      {placed.cols, placed.rows}.should eq({2, 2})
      term.cursor.should eq({2, 1})
      term.place_image(image(16, 32), cols: 4, cursor: :below).rows.should eq 4
      term.cursor.should eq({2, 5})
      term.place_image(image, rows: 1, at: {0, 0}).cols.should eq 1
      term.cursor.should eq({2, 5})
      placed.move(3, 3)
      placed.cell.should eq({3, 3})
      term.placement_cell(placed).should eq({3, 3})
      term.placements.size.should eq 3
      placed.remove
      placed.placed?.should be_false
      term.remove_images { |p| p.cols == 1 }
      term.placements.size.should eq 1
      term.erase_display(:all)
      term.placements.should be_empty
      expect_raises(IndexError) { term.place_image(image, at: {10, 0}) }
    end

    it "keeps images relative to others" do
      term = Terminal.new(10, 6)
      frame = term.place_image(image, at: {2, 1})
      photo = term.place_image(image, relative_to: frame, at: {-1, 2})
      label = term.place_image(image, relative_to: photo)
      term.cursor.should eq({0, 0})
      term.placement_cell(photo).should eq({3, 1})
      frame.move(5, 0)
      photo.move(1, 1)
      {term.placement_cell(photo), term.placement_cell(label)}.should eq({ {1, 6}, {1, 6} })
      term.move_to(0, 5)
      term.write("\n")
      term.placement_cell(label).should eq({0, 6})
      other = term.place_image(image, at: {0, 0})
      frame.remove
      {photo.placed?, label.placed?, other.placed?}.should eq({false, false, true})
      expect_raises(ArgumentError, "gone") { term.place_image(image, relative_to: photo) }
      Terminal::MAX_RELATIVE_DEPTH.times { other = term.place_image(image, relative_to: other) }
      expect_raises(ArgumentError, "more than 8") { term.place_image(image, relative_to: other) }
    end

    it "scrolls images with the text" do
      term = Terminal.new(10, 3)
      placed = term.place_image(image, at: {0, 2})
      term.write("\n\n\n")
      term.placement_cell(placed).should eq({1, 0})
    end

    it "shows images in cells" do
      term = Terminal.new(10, 4)
      inline = term.inline_image(image(32, 32), cols: 4, rows: 2)
      term.column = 1
      term.write_image(inline)
      term.cursor.should eq({5, 1})
      term.insert_lines
      runs = [] of {Int32, Int32, Int32, Int32, Int32}
      term.each_view_row do |y, ref|
        term.each_inline(ref) { |x, n, _, row, col| runs << {y, x, n, row, col} }
      end
      runs.should eq [{0, 1, 4, 0, 0}, {2, 1, 4, 1, 0}]
      inline.remove
      term.graphics.inline.should be_empty
    end

    it "plays, composes and edits frames" do
      pic = Terminal::Image.new(2, 1, Bytes[255, 0, 0, 255, 0, 0, 0, 0], gap: 10)
      pic.add_frame(base: 0, gap: 10).should eq 1
      pic.draw(Bytes[0, 0, 255, 255], 1, 0, 1, 1, index: 1)
      pic.frame(1).should eq Bytes[255, 0, 0, 255, 0, 0, 255, 255]
      pic.copy(1, 0, from_x: 1, width: 1, replace: true)
      pic.frame(0).should eq Bytes[0, 0, 255, 255, 0, 0, 0, 0]
      pic.draw(Bytes[0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255], -1, 0, 2, 2, index: 0)
      pic.frame(0)[0, 4].should eq Bytes[0, 255, 0, 255]
      pic.play(2)
      pic.advance(0.0).should eq 10
      pic.advance(10.0).should eq 10
      pic.current.should eq 1
      pic.advance(20.0)
      pic.current.should eq 0
      pic.advance(30.0)
      pic.advance(40.0).should be_nil
      pic.current.should eq 1
      pic.playing?.should be_false
      pic.delete_frame(0)
      pic.frame_count.should eq 1
      expect_raises(ArgumentError) { pic.delete_frame(0) }
    end

    it "shows single frames and stops" do
      pic = Terminal::Image.new(1, 1, Bytes[1, 1, 1, 255])
      pic.add_frame(Bytes[2, 2, 2, 255], 30)
      pic.gap(1).should eq 30
      version = pic.version
      pic.show(1)
      pic.pixels[0].should eq 2
      pic.version.should_not eq version
      pic.play
      pic.stop
      pic.playing?.should be_false
    end

    it "reads RGB pixels and PNG files" do
      Terminal::Image.rgb(1, 1, Bytes[1, 2, 3]).pixels.should eq Bytes[1, 2, 3, 255]
      png = VTUtil::PNG.encode(Bytes[9, 8, 7, 255], 1, 1)
      Terminal::Image.decode(png).pixels.should eq Bytes[9, 8, 7, 255]
      Terminal::Image.decode?("no".to_slice).should be_nil
      expect_raises(ArgumentError) { Terminal::Image.new(2, 2, Bytes.new(4)) }
    end
  end

  describe "glyphs" do
    it "parses glyphs of the glyph protocol" do
      term = Terminal.new(4, 1)
      glyph = Terminal::Glyph.parse("fill=nonzero,fg:M0 0L10 0 10 10z", "0,0,10,10")
      term.register_glyph('\u{100000}', glyph)
      term.glyph?('\u{100000}').should be_true
      error = expect_raises(VTUtil::Glyphs::Error) { Terminal::Glyph.parse("bogus", "0,0,10,10") }
      error.reason.code.should eq "malformed_payload"
    end

    it "builds glyphs from SVG paths" do
      glyph = Terminal::Glyph.new(view_box: {0.0, 0.0, 10.0, 10.0}, width: 2, fit: :cover, halign: :start) do |g|
        g.fill("M0 0H10V10H0Z", "#ff0000", opacity: 0.5)
        g.clip("M0 0H5V10H0Z", rule: :even_odd) do
          g.stroke("M0 0L10 10", 1.5, cap: :butt, join: :miter, transform: {1.0, 0.0, 0.0, 1.0, 0.5, 0.0})
          g.fill("M1 1h2v2z", Terminal::Glyph::Gradient.linear({0.0, 0.0}, {10.0, 0.0},
            [Terminal::Glyph::Stop.new(0.0, "red"), Terminal::Glyph::Stop.new(1.0, nil, 0.25)], spread: :reflect))
        end
        g.fill("M1 1h2v2z", Terminal::Glyph::Gradient.radial({5.0, 5.0}, 4.0,
          [Terminal::Glyph::Stop.new(0.0, 3), Terminal::Glyph::Stop.new(1.0, "blue")]))
      end
      glyph.vector.layers.map(&.kind.to_s).should eq %w[Fill Clip Stroke Fill Fill]
      glyph.vector.width.should eq 2
      term = Terminal.new
      term.register_glyph('\u{100000}', glyph)
      term.glyph?('\u{100000}').should be_true
      term.unregister_glyph('\u{100000}')
      term.glyph?('\u{100000}').should be_false
      expect_raises(ArgumentError) { term.register_glyph('a', glyph) }
      expect_raises(ArgumentError, "invalid glyph: malformed payload") do
        Terminal::Glyph.new(view_box: {0.0, 0.0, 1.0, 1.0}, &.fill("nonsense"))
      end
    end
  end

  describe "smooth scrolling" do
    it "scrolls a region by pixels and back" do
      term = filled(6, 5)
      region = term.smooth_region(0, 1, height: 3)
      region.scroll_by(4).should eq 1
      {region.offset, region.position}.should eq({12, 4})
      rows(term).should eq ["aaaaaa", "cccccc", "dddddd", "", "eeeeee"]
      region.scroll_by(12).should eq 0
      region.offset.should eq 0
      region.scroll_to(0).should eq -1
      rows(term).should eq ["aaaaaa", "bbbbbb", "cccccc", "dddddd", "eeeeee"]
      region.active?.should be_true
      expect_raises(ArgumentError) { term.smooth_region(0, 2, height: 1) }
      region.remove
      region.active?.should be_false
      region.scroll_by(4).should eq 0
    end

    it "scrolls rows into the history and sideways" do
      term = filled(6, 3)
      region = term.smooth_region(scrollback: true)
      region.scroll_by(16).should eq 1
      term.history_size.should eq 1
      region.scroll_by(-16)
      term.history_size.should eq 0
      rows(term).should eq ["aaaaaa", "bbbbbb", "cccccc"]
      term.resize(8, 3)
      region.active?.should be_false
      side = term.smooth_region(width: 4, height: 1, vertical: false)
      side.scroll_by(8)
      term.row_text(0).should eq "aaa aa"
      expect_raises(ArgumentError) { term.smooth_region(1, 1, scrollback: true) }
    end

    it "finds and replaces regions by id" do
      term = filled(6, 5)
      first = term.smooth_region(0, 1, height: 3, id: 7)
      term.smooth_region?(7).should be first
      term.smooth_region?(0).should be_nil
      first.scroll_by(16)
      {first.kept_before, first.kept_after}.should eq({1, 0})
      second = term.smooth_region(0, 1, height: 2, id: 7)
      first.active?.should be_false
      term.smooth_region?(7).should be second
      second.id.should eq 7
      term.reset
      term.smooth_region?(7).should be_nil
    end
  end

  describe "colors and cursors" do
    it "changes, saves and resets colors" do
      term = Terminal.new
      changes = 0
      term.on(Event::ColorsChanged) { changes += 1 }
      term.colors[1] = "#010203"
      term.colors[1].should eq({1_u8, 2_u8, 3_u8})
      term.colors.push
      term.colors.background = 1
      term.colors.background.should eq({1_u8, 2_u8, 3_u8})
      term.colors.bold = Color.rgb(4, 5, 6)
      term.colors.bold.should eq({4_u8, 5_u8, 6_u8})
      term.colors.pop
      term.colors.bold.should be_nil
      term.colors[1] = nil
      term.colors.reset
      changes.should eq 5
      expect_raises(IndexError) { term.colors[256] }
    end

    it "saves colors in numbered slots" do
      term = Terminal.new
      colors = term.colors
      colors[1] = "#010101"
      colors.push
      colors[1] = "#020202"
      colors.push(5)
      colors[1] = "#030303"
      {colors.saved_top, colors.saved_count}.should eq({5, 2})
      colors.pop(1)
      colors[1].should eq({1_u8, 1_u8, 1_u8})
      {colors.saved_top, colors.saved_count}.should eq({5, 1})
      colors.pop
      colors[1].should eq({2_u8, 2_u8, 2_u8})
      {colors.saved_top, colors.saved_count}.should eq({4, 0})
      colors.push(11)
      colors.saved_count.should eq 0
      colors.push
      term.reset
      {colors.saved_top, colors.saved_count}.should eq({0, 0})
    end

    it "reads and sets extra colors by index" do
      term = Terminal.new
      term.colors[VTUtil::Palette::FOREGROUND] = {1_u8, 2_u8, 3_u8}
      term.colors.foreground.should eq({1_u8, 2_u8, 3_u8})
      term.colors[VTUtil::Palette::SPECIAL_BOLD] = "#040506"
      term.colors.bold.should eq({4_u8, 5_u8, 6_u8})
      term.colors[VTUtil::Palette::SPECIAL_BOLD] = nil
      term.colors.bold.should be_nil
      term.colors[VTUtil::Palette::POINTER_BACKGROUND].should be_a(VTUtil::Palette::RGB)
      expect_raises(IndexError) { term.colors[VTUtil::Palette::VISUAL_BELL + 1] }
    end

    it "reports and restores character sets" do
      term = Terminal.new
      term.designate(1, :dec_special)
      term.invoke(1)
      saved = term.charsets
      {saved[1], saved.gl, saved.gr}.should eq({Terminal::Charset::DECSpecial, 1, 2})
      term.reset
      term.charsets.gl.should eq 0
      term.charsets = saved
      term.write("q")
      term.row_text(0).should eq "─"
    end

    it "keeps extra cursors" do
      term = Terminal.new(5, 5)
      term.add_cursor(1, 2, :steady_bar)
      term.add_cursor(3, 3)
      term.extra_cursor_color = "red"
      term.extra_cursor_text_color = 0
      term.extra_cursors.should eq [{1, 2, Terminal::CursorStyle::SteadyBar}, {3, 3, Terminal::CursorStyle::Default}]
      term.remove_cursor(1, 2)
      term.extra_cursors.size.should eq 1
      term.clear_cursors
      term.extra_cursors.should be_empty
    end
  end

  describe "the host" do
    it "tells of every title set, the same one again too" do
      term = Terminal.new(10, 2)
      titles = [] of String
      term.on(Event::Title) { |ev| titles << ev.text }
      term.title = "a"
      term.title = "a"
      titles.should eq ["a", "a"]
    end

    it "tints the rows of remote and elevated contexts, the alternate screen by the contexts there are" do
      term = Terminal.new(10, 4)
      term.write("a\n")
      term.start_context(:remote)
      term.write("b\n")
      term.start_context(:command)
      term.end_context
      term.tints.map { |(r, k)| {r.begin, r.end == Int32::MAX, k} }.should eq [{1, true, Terminal::Context::Kind::Remote}]
      term.end_context
      term.tints.map { |(r, k)| {r.begin, r.end} }.should eq [{1, 1}]
      term.start_context(:elevate)
      term.set_mode(:alt_screen, true)
      term.tints.should eq [{0..Int32::MAX, Terminal::Context::Kind::Elevate}]
      term.set_mode(:alt_screen, false)
      term.reset
      term.tints.should be_empty
    end

    it "drops the tint of rows erased or cleared from the history" do
      term = Terminal.new(10, 3, Terminal::Options.new(history: 10))
      term.start_context(:remote)
      term.write("a\n")
      term.end_context
      term.write("b\n")
      term.start_context(:elevate)
      term.write("c\nd\ne")
      term.tints.map { |(r, k)| {r.begin, r.end == Int32::MAX ? -1 : r.end, k.elevate?} }.should eq [{0, 0, false}, {2, -1, true}]
      term.erase_display(:all)
      term.tints.map { |(r, k)| {r.begin, r.end == Int32::MAX ? -1 : r.end, k.elevate?} }.should eq [{0, 0, false}, {2, -1, true}]
      term.clear_history
      term.tints.map { |(r, k)| {r.begin, r.end == Int32::MAX ? -1 : r.end} }.should eq [{0, -1}]
      term.end_context
      term.write("\n")
      term.erase_display(:all)
      term.tints.should eq [{0..0, Terminal::Context::Kind::Elevate}]
      term.clear_history
      term.tints.should be_empty
    end

    it "fills the badge's variables in" do
      term = Terminal.new(12, 3)
      term.set_user_var("branch", "main")
      term.working_directory = "file://host/tmp/a%20b"
      term.badge = "\\(user.branch) \\( session.columns )x\\(session.rows) \\(session.path)\\(nope)"
      term.badge_text.should eq "main 12x3 /tmp/a b"
      term.variable("user.none").should be_nil
    end

    it "saves the title and the icon title apart" do
      term = Terminal.new
      term.title = "t1"
      term.icon_title = "i1"
      term.push_title(icon: false)
      term.push_title(title: false)
      term.title = "t2"
      term.icon_title = "i2"
      term.pop_title
      {term.title, term.icon_title}.should eq({"t2", "i1"})
      term.pop_title(title: false)
      {term.title, term.icon_title}.should eq({"t2", "i1"})
      term.push_title
      term.title = "t3"
      term.pop_title(icon: false)
      {term.title, term.icon_title}.should eq({"t2", "i1"})
    end

    it "hears what the terminal asks for" do
      term = Terminal.new
      events = [] of Terminal::AnyEvent
      handler = term.on_event { |ev| events << ev }
      term.title = "one"
      term.push_title
      term.title = "two"
      term.pop_title
      term.icon_title = "icon"
      term.app_id = "org.example.app"
      term.write("\a")
      term.copy("text", :primary)
      note = term.notify("done", "all of it")
      term.report_status(:working, progress: 150)
      term.statuses.map(&.progress).should eq [100]
      term.clear_status
      term.pointer_shape = :text
      term.push_pointer_shape(:wait)
      term.pop_pointer_shape
      term.set_user_var("k", "v")
      term.user_vars.should eq({"k" => "v"})
      term.badge = "b"
      term.leds = Terminal::Leds::CapsLock
      term.window_action(:maximize)
      term.move_window(3, 4)
      term.request_size(rows: 10)
      term.request_attention(:once)
      events.should eq [
        Event::Title.new("one"), Event::Title.new("two"), Event::Title.new("one"), Event::IconTitle.new("icon"),
        Event::AppId.new("org.example.app"), Event::Bell.new, Event::Clipboard.new(:primary, "text"), Event::Notification.new(note),
        Event::StatusChanged.new("", Terminal::ProgramStatus.new("", :working, progress: 100)),
        Event::StatusChanged.new("", nil), Event::PointerChanged.new(:text), Event::PointerChanged.new(:wait),
        Event::PointerChanged.new(:text), Event::UserVar.new("k", "v"), Event::Badge.new("b"),
        Event::LedsChanged.new(Terminal::Leds::CapsLock), Event::WindowOp.new(:maximize), Event::WindowMove.new(3, 4),
        Event::SizeRequest.new(nil, 10), Event::AttentionRequest.new(:once),
      ] of Terminal::AnyEvent
      term.off(handler)
      term.bell
      events.size.should eq 20
    end

    it "shares clipboard data of any type" do
      term = Terminal.new
      written = [] of Event::Clipboard
      term.on(Event::Clipboard) { |ev| written << ev }
      term.copy({"text/html" => "<b>1</b>", "text/plain" => "1"})
      term.copy({"image/png" => Bytes[1, 2]}, :primary)
      term.copy(image(2, 1))
      written[0].text.should eq "1"
      written[0].data.should eq({"text/html" => "<b>1</b>".to_slice, "text/plain" => "1".to_slice})
      written[1].should eq Event::Clipboard.new(:primary, "", {"image/png" => Bytes[1, 2]})
      Terminal::Image.decode(written[2].data.not_nil!["image/png"]).pixels.should eq image(2, 1).pixels
      term.on(Event::ClipboardRead) { |ev| ev.reply.call(ev.mime == "image/png" ? Bytes[9] : nil) }
      term.on(Event::ClipboardTypes) { |ev| ev.reply.call(["image/png"]) }
      got = [] of Bytes? | Array(String)
      term.read_clipboard("image/png") { |data| got << data }
      term.read_clipboard { |data| got << data }
      term.clipboard_types { |types| got << types }
      got.should eq [Bytes[9], nil, ["image/png"]]
    end

    it "tells what the user does with a notification" do
      term = Terminal.new
      shown = [] of Terminal::Notification
      gone = [] of Terminal::Notification
      term.on(Event::Notification) { |ev| shown << ev.notification }
      term.on(Event::NotificationClosed) { |ev| gone << ev.notification }
      heard = [] of Int32? | String
      note = term.notify("t", "b", id: "x", urgency: :critical, buttons: ["Yes", "No"], timeout: 2.seconds)
      note.on_activate { |button| heard << button }.on_close { heard << "closed" }
      shown.should eq [note]
      {note.urgency.critical?, note.buttons, note.timeout}.should eq({true, ["Yes", "No"], 2.seconds})
      note.activated
      note.activated(1)
      note.activated(2)
      note.close
      gone.should eq [note]
      note.closed!
      note.closed!
      note.activated
      heard.should eq [nil, 1, "closed"]
    end

    it "keeps track of contexts" do
      term = Terminal.new(10, 3)
      events = [] of Event::ContextStarted | Event::ContextEnded
      term.on(Event::ContextStarted) { |ev| events << ev }
      term.on(Event::ContextEnded) { |ev| events << ev }
      remote = term.start_context(:remote, hostname: "far", user: "me")
      term.in_context(Terminal::Context.new(:elevate, user: "root")) do |t|
        t.start_context(:command, command_line: "ls")
        t.contexts.map(&.kind.to_s).should eq %w[Remote Elevate Command]
        t.write("a\n")
      end
      term.contexts.should eq [remote]
      term.end_context(3)
      term.end_context
      events.last.should eq Event::ContextEnded.new(remote, 3)
      events.size.should eq 6
      term.write("b\nc\nd\ne")
      term.scroll_to_context(-1).should be_true
      term.view_offset.should eq term.history_size
    end

    it "reports the working directory" do
      term = Terminal.new
      paths = [] of String?
      term.on(Event::WorkingDirectory) { |ev| paths << ev.path }
      term.working_directory = "/tmp/a b"
      term.working_directory = "file://host/tmp/c%20d"
      paths.should eq ["/tmp/a b", "/tmp/c d"]
      expect_raises(ArgumentError) { term.working_directory = "relative" }
    end
  end
end
