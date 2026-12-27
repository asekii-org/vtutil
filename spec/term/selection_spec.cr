require "spec"
require "../../src/vtutil/term"

private alias Terminal = VTUtil::Terminal

private def term(cols = 10, rows = 5, **opts) : Terminal
  Terminal.new(cols, rows, Terminal::Options.new(**opts))
end

describe Terminal do
  describe "selection" do
    it "selects characters across rows and joins wrapped rows" do
      t = term(5, 3)
      t.write("abcdefg\nxyz")
      t.select(1, 0)
      t.extend_selection(1, 2)
      t.selected_text.should eq "bcdefg\nxy"
    end

    it "selects backwards" do
      t = term(10, 2)
      t.write("hello world")
      t.select(7, 0)
      t.extend_selection(2, 0)
      t.selected_text.should eq "llo wo"
    end

    it "selects words and lines" do
      t = term(12, 3)
      t.write("one two-x\nthree")
      t.select(5, 0, Terminal::SelectionKind::Words)
      t.selected_text.should eq "two-x"
      t.select(1, 1, Terminal::SelectionKind::Lines)
      t.selected_text.should eq "three"
    end

    it "selects a block" do
      t = term(6, 3)
      t.write("abcdef\nghijkl\nmnopqr")
      t.select(1, 0, Terminal::SelectionKind::Block)
      t.extend_selection(2, 2)
      t.selected_text.should eq "bc\nhi\nno"
    end

    it "keeps the selection on its text while the screen scrolls" do
      t = term(5, 2)
      t.write("aa\nbb")
      t.select(0, 1)
      t.extend_selection(1, 1)
      t.write("\ncc")
      t.selected_text.should eq "bb"
    end

    it "selects everything and clears" do
      t = term(5, 2)
      t.write("1\n2\n3")
      t.select_all
      t.selected_text.should eq "1\n2\n3"
      t.clear_selection
      t.selection?.should be_false
    end

    it "leaves the parts of inline images blank" do
      t = term(6, 2)
      t.write("a")
      t.write_image(t.inline_image(Terminal::Image.new(1, 1, Bytes.new(4)), cols: 2, rows: 1))
      t.write("b")
      t.select_all
      t.selected_text.should eq "a  b\n"
      t.search("b").should be_true
    end

    it "goes when its text changes, and stays when other text does" do
      t = term(6, 3)
      t.write("one\ntwo\nthree")
      t.select(0, 1)
      t.extend_selection(2, 1)
      t.move_to(0, 0)
      t.write("ONE")
      t.selected_text.should eq "two"
      t.resize(8, 3)
      t.selected_text.should eq "two"
      t.move_to(1, 1)
      t.write("W")
      t.selection?.should be_false
      t.select(0, 2, :words)
      t.erase_display(:all)
      t.selected_text.should be_nil
    end

    it "keeps a selection that reaches into blank rows the screen drops on shrinking" do
      t = term(10, 5)
      t.write("one\ntwo")
      t.move_to(0, 0)
      t.select(0, 1)
      t.extend_selection(9, 4)
      t.resize(10, 2)
      t.selected_text.should eq "two"
      t.resize(6, 1)
      t.selected_text.should eq "two"
      t.resize(10, 5)
      t.selected_text.should eq "two"
    end

    it "selects the same place of double width rows in a block" do
      t = term(12, 3)
      t.write("abcdefghijkl\nmnopqr")
      t.line_size = :double_width
      t.write("\nstuvwxyzABCD")
      t.select(2, 0, :block)
      t.extend_selection(2, 1) # columns 4 and 5 of the others
      t.selected_text.should eq "cdef\nno"
      t.extend_selection(7, 2)
      t.selected_text.should eq "cdefgh\nnop\nuvwxyz"
    end

    it "ends with a reset" do
      t = term(5, 2)
      t.write("1\n2\n3")
      t.search("1")
      t.start_copy_mode
      t.select_all
      t.reset
      {t.selection?, t.copy_mode?, t.search_pattern}.should eq({false, false, nil})
    end

    it "reports the selected columns of a row" do
      t = term(5, 2)
      t.write("abcde")
      t.select(1, 0)
      t.extend_selection(3, 0)
      t.selection_span(t.view_ref(0)).should eq({1, 3})
      t.selection_span(t.view_ref(1)).should be_nil
    end
  end

  describe "search matches" do
    it "lists them from the bottom up with the current one" do
      t = term(10, 3)
      t.write("foo 1 foo\nx\nFoo\ny\nfoo")
      t.search_matches.should be_empty
      t.search("foo")
      matches = t.search_matches
      matches.map(&.from).should eq [{0, 2}, {0, 0}, {6, -2}, {0, -2}]
      matches.map(&.to).should eq [{2, 2}, {2, 0}, {8, -2}, {2, -2}]
      matches.map { |match| t.text(match.from, match.to) }.should eq ["foo", "Foo", "foo", "foo"]
      4.times do |n|
        t.search_matches.index(&.current?).should eq n
        t.search_next.should eq n < 3
      end
      t.search_next(false)
      t.search_matches.index(&.current?).should eq 2
      t.search_matches(limit: 2).should eq matches.first(2).map { |m| Terminal::SearchMatch.new(m.from, m.to, false) }
      t.search_matches(limit: 0).should be_empty
      t.clear_search
      t.search_matches.should be_empty
    end

    it "gives both ends of a match over wrapped rows" do
      t = term(4, 3)
      t.write("abcdefgh")
      t.search("cdef")
      match = t.search_matches.first
      {match.from, match.to}.should eq({ {2, 0}, {1, 1} })
    end

    it "stops reading at a break" do
      t = term(10, 3)
      5.times { t.write("foo\n") }
      t.search("foo")
      seen = 0
      t.each_search_match do
        seen += 1
        break
      end
      seen.should eq 1
    end
  end

  describe "search" do
    it "finds matches from the bottom up and scrolls to them" do
      t = term(10, 2)
      t.write("foo 1\nbar\nfoo 2\nbaz\nqux")
      t.search("foo").should be_true
      t.view_offset.should be > 0
      (0...t.rows).any? { |y| t.search_spans(t.view_ref(y)).any?(&.[2]) }.should be_true
      t.search_next.should be_true
      t.search_next.should be_false
      t.search_next(false).should be_true
    end

    it "ignores case for lowercase queries only" do
      t = term(10, 2)
      t.write("Hello")
      t.search("hello").should be_true
      t.search("HELLO").should be_false
      t.search(/H.l+o/).should be_true
    end

    it "finds text across wrapped rows" do
      t = term(4, 3)
      t.write("abcdefgh")
      t.search("cdef").should be_true
      t.search_spans(t.view_ref(0)).should eq [{2, 3, true}]
      t.search_spans(t.view_ref(1)).should eq [{0, 1, true}]
    end
  end
end

describe Terminal do
  describe "copy mode" do
    it "starts at the cursor and ends" do
      t = term(10, 3)
      t.write("ab\ncd")
      t.copy_mode?.should be_false
      t.copy_cursor.should be_nil
      t.start_copy_mode
      t.copy_mode?.should be_true
      t.copy_cursor.should eq({2, 1})
      t.stop_copy_mode
      t.copy_mode?.should be_false
    end

    it "moves by columns and rows, clamped" do
      t = term(5, 3)
      t.write("abc\ndef")
      t.start_copy_mode
      t.move_copy_cursor(Terminal::CopyMotion::Left, 2)
      t.copy_cursor.should eq({1, 1})
      t.move_copy_cursor(Terminal::CopyMotion::Up, 5)
      t.copy_cursor.should eq({1, 0})
      t.move_copy_cursor(Terminal::CopyMotion::Right, 9)
      t.copy_cursor.should eq({4, 0})
    end

    it "moves by words across rows and wrapped rows" do
      t = term(8, 3)
      t.write("one two-x\n  three")
      t.start_copy_mode
      t.move_copy_cursor(Terminal::CopyMotion::Top)
      t.copy_cursor.should eq({0, 0})
      t.move_copy_cursor(Terminal::CopyMotion::WordNext)
      t.copy_cursor.should eq({4, 0})
      t.move_copy_cursor(Terminal::CopyMotion::WordEnd)
      t.copy_cursor.should eq({0, 1})
      t.move_copy_cursor(Terminal::CopyMotion::WordNext)
      t.copy_cursor.should eq({2, 2})
      t.move_copy_cursor(Terminal::CopyMotion::WordEnd)
      t.copy_cursor.should eq({6, 2})
      t.move_copy_cursor(Terminal::CopyMotion::WordPrevious)
      t.copy_cursor.should eq({2, 2})
      t.move_copy_cursor(Terminal::CopyMotion::WordPrevious)
      t.copy_cursor.should eq({4, 0})
      t.move_copy_cursor(Terminal::CopyMotion::WordPrevious, 2)
      t.copy_cursor.should eq({0, 0})
    end

    it "goes to line ends, view rows, the top and the bottom" do
      t = term(10, 4)
      t.write("  ab cd\nxy\n")
      t.start_copy_mode
      t.move_copy_cursor(Terminal::CopyMotion::Top)
      t.copy_cursor.should eq({2, 0})
      t.move_copy_cursor(Terminal::CopyMotion::LineEnd)
      t.copy_cursor.should eq({6, 0})
      t.move_copy_cursor(Terminal::CopyMotion::LineStart)
      t.copy_cursor.should eq({0, 0})
      t.move_copy_cursor(Terminal::CopyMotion::LineText)
      t.copy_cursor.should eq({2, 0})
      t.move_copy_cursor(Terminal::CopyMotion::Bottom)
      t.copy_cursor.should eq({0, 1})
      t.move_copy_cursor(Terminal::CopyMotion::ViewBottom)
      t.copy_cursor.should eq({0, 3})
    end

    it "scrolls the view to keep the cursor in it" do
      t = term(5, 2, history: 50)
      t.write((1..10).join("\n"))
      t.start_copy_mode
      t.move_copy_cursor(Terminal::CopyMotion::Up, 4)
      t.view_offset.should eq 3
      t.copy_cursor.should eq({2, 0})
      t.move_copy_cursor(Terminal::CopyMotion::Top)
      t.copy_cursor.should eq({0, 0})
      t.view_offset.should eq 8
      t.move_copy_cursor(Terminal::CopyMotion::PageDown)
      t.view_offset.should eq 7
      t.move_copy_cursor(Terminal::CopyMotion::Bottom)
      t.view_offset.should eq 0
      t.copy_cursor.should eq({0, 1})
    end

    it "jumps between prompts" do
      t = term(10, 6)
      2.times do |i|
        t.mark_prompt
        t.write("$ #{i}\nout\n")
      end
      t.start_copy_mode
      t.move_copy_cursor(Terminal::CopyMotion::PreviousPrompt)
      t.copy_cursor.should eq({0, 2})
      t.move_copy_cursor(Terminal::CopyMotion::PreviousPrompt)
      t.copy_cursor.should eq({0, 0})
      t.move_copy_cursor(Terminal::CopyMotion::NextPrompt)
      t.copy_cursor.should eq({0, 2})
    end

    it "selects from the cursor, by characters, lines and blocks" do
      t = term(10, 3)
      t.write("hello world\nabc")
      t.start_copy_mode
      t.move_copy_cursor(Terminal::CopyMotion::Top)
      t.select_from_copy_cursor
      t.move_copy_cursor(Terminal::CopyMotion::WordEnd)
      t.selected_text.should eq "hello"
      t.select_from_copy_cursor(Terminal::SelectionKind::Lines)
      t.selected_text.should eq "hello world"
      t.move_copy_cursor(Terminal::CopyMotion::Down, 2)
      t.select_from_copy_cursor(Terminal::SelectionKind::Block)
      t.selected_text.should eq "hello\nd\nabc"
      t.select_from_copy_cursor(Terminal::SelectionKind::Block)
      t.selection?.should be_false
    end

    it "moves to a pointed cell, scrolling and extending the selection" do
      t = term(10, 2)
      t.write("one\ntwo\nthree\nfour")
      t.place_copy_cursor(1, 0)
      t.copy_cursor.should be_nil
      t.start_copy_mode
      t.place_copy_cursor(1, 0)
      t.copy_cursor.should eq({1, 0})
      t.select_from_copy_cursor
      t.place_copy_cursor(2, 1)
      t.selected_text.should eq "hree\nfou"
      t.place_copy_cursor(0, -1)
      t.copy_cursor.should eq({0, 0})
      t.view_offset.should eq 1
      t.selected_text.should eq "two\nth"
      t.place_copy_cursor(99, 99)
      t.copy_cursor.should eq({9, 1})
    end

    it "finds search matches from the cursor" do
      t = term(10, 4)
      t.write("foo 1\nbar\nfoo 2\nbaz")
      t.search("foo").should be_true
      t.start_copy_mode
      t.find_from_copy_cursor.should be_true
      t.copy_cursor.should eq({0, 2})
      t.find_from_copy_cursor.should be_true
      t.copy_cursor.should eq({0, 0})
      t.find_from_copy_cursor.should be_false
      t.find_from_copy_cursor(backward: false).should be_true
      t.copy_cursor.should eq({0, 2})
    end

    it "goes off when the alternate screen comes" do
      t = term(10, 3)
      t.start_copy_mode
      t.alternate_screen = true
      t.copy_mode?.should be_false
    end
  end
end
