require "unicodeutil"
require "./modes"
require "./screen/screen"
require "./events"

module VTUtil
  # Holds a terminal screen driven from Crystal: text with colors and attributes,
  # a cursor, margins, scrolling, history, pages, an alternate screen and a
  # status line, hyperlinks, sized text, vector glyphs, images and smooth
  # scrolling regions. Every feature of the escape sequences it stands for
  # is a method; nothing is parsed.
  #
  # ```
  # term = VTUtil::Terminal.new(80, 24)
  # term.write("hello ", VTUtil::Terminal::Pen.new(fg: VTUtil::Color.index(2), bold: true))
  # term.write("world\n")
  # term.row_text(0) # => "hello world"
  # term.cursor      # => {0, 1}
  # ```
  #
  # Positions count from 0: *x* columns from the left, *y* rows from the top
  # of the screen; negative rows reach into the history where noted.
  # tesserula's `View` shows a terminal in a window. Call a terminal
  # only from the thread that runs its surface.
  class Terminal
    # Returns how a terminal is laid out when it is made: *history* rows
    # kept above the screen, *pages* VT pages (1-6), *reflow* rewrapping
    # text when the columns change, *ambiguous* the width of East Asian
    # Ambiguous characters (1 or 2), *word_chars* the characters besides
    # letters and digits that are part of words when selecting.
    record Options, history : Int32 = 10_000, pages : Int32 = 1, reflow : Bool = true, ambiguous : Int32 = 1,
      word_chars : String = "-_./~:@?&=%+#"

    getter options : Options

    @modes = Modes.new
    @pages : Array(Screen)
    @alt : Screen
    @status : Screen
    @screen : Screen
    # The page the cursor is on and the page shown.
    @page = 0
    @shown = 0
    @height : Int32
    # Whether writing goes to the status line (DECSASD).
    @on_status = false
    @full_damage = true
    # The top row shown while the view is scrolled into the history.
    @view : Pin? = nil
    @generation = 0_u64
    @notify : Proc(Nil)? = nil

    # Returns a terminal of *cols* x *rows* cells.
    def initialize(cols : Int32 = 80, rows : Int32 = 24, @options : Options = Options.new)
      cols = Math.max(cols, 1)
      rows = Math.max(rows, 1)
      @height = rows
      @pages = [new_screen(cols, rows, @options.history)]
      @alt = new_screen(cols, rows, 0)
      @status = new_screen(cols, 1, 0)
      @screen = @pages[0]
    end

    private def new_screen(cols : Int32, rows : Int32, history : Int32) : Screen
      Screen.new(cols, rows, history, @modes, @options.ambiguous)
    end

    def cols : Int32
      @screen.cols
    end

    # Returns the rows of the main area, without the status line.
    def rows : Int32
      main.rows
    end

    # Returns the rows of the whole terminal, the status line included.
    def height : Int32
      @height
    end

    # Returns the size in cells of the whole terminal: columns and rows,
    # the status line included.
    def size : {Int32, Int32}
      {cols, @height}
    end

    # Returns the cursor's column and row; the row is `#rows` while writing
    # goes to the status line.
    def cursor : {Int32, Int32}
      c = @screen.cursor
      {c.x, @on_status ? rows : c.y}
    end

    # Returns whether the cursor shows: `Mode::CursorVisible`, on the page
    # shown and with the view at the bottom of the history.
    def cursor_visible? : Bool
      @modes[Mode::CursorVisible] && (@on_status || @modes[Mode::AltScreen] || @page == @shown) && @view.nil?
    end

    # Returns whether *mode* is set.
    def mode?(mode : Mode) : Bool
      @modes[mode]
    end

    # Returns the text of row *y*, trailing blanks dropped; negative rows
    # are history. Raises `IndexError` outside the history and the screen.
    def row_text(y : Int32) : String
      main.row_text(y)
    end

    def status_text : String
      @status.row_text(0)
    end

    # Returns cell *x*, *y*, of page *page* when given; negative rows are
    # history. Raises `IndexError` outside the history and the screen.
    def cell(x : Int32, y : Int32, *, page : Int32? = nil) : Cell
      (page ? page_for(page) : main).cell(x, y)
    end

    # Returns the text of the history and the screen, rows joined by
    # newlines and wrapped rows joined into their lines.
    def text(history : Bool = true) : String
      list = main.list
      first = history ? list.first_shown : list.active_top
      from = list.at(first)
      to = list[rows - 1]
      text_between(list, from, 0, to, cols - 1).rstrip('\n')
    end

    # Returns the text from cell *from* to cell *to*, both included, in either
    # order: rows joined by newlines, wrapped rows joined into their lines and
    # trailing blanks dropped. Negative rows are history; cells past the
    # history, the screen or a row count as the nearest one on them.
    #
    # ```
    # term.write("hello world\nbye")
    # term.text({6, 0}, {1, 1}) # => "world\nby"
    # ```
    def text(from : {Int32, Int32}, to : {Int32, Int32}) : String
      list = main.list
      i0, i1 = text_row(list, from[1]), text_row(list, to[1])
      c0, c1 = from[0].clamp(0, cols - 1), to[0].clamp(0, cols - 1)
      i0, c0, i1, c1 = i1, c1, i0, c0 if {i1, c1} < {i0, c0}
      text_between(list, list.at(i0), c0, list.at(i1), c1)
    end

    # The index in *list* of row *y*, negative rows history, clamped to the
    # history and the screen.
    private def text_row(list : PageList, y : Int32) : Int32
      (list.active_top + y).clamp(list.first_shown, list.active_top + rows - 1)
    end

    # Returns the rows of history kept above the screen.
    def history_size : Int32
      shown_screen.list.history
    end

    # Returns the most rows of history the main screen keeps.
    def history_limit : Int32
      main.list.history_limit
    end

    # Returns the rows of history and screen.
    def line_count : Int32
      history_size + rows
    end

    # Compresses the history; call it once writing pauses.
    def compact : Nil
      @pages.each(&.list.compact)
    end

    # Resizes the terminal to *cols* x *rows* cells, the status line
    # included; text rewraps on the first page when `Options#reflow`.
    # Emits `Event::Resized`.
    def resize(cols : Int32, rows : Int32) : Nil
      cols = Math.max(cols, 1)
      rows = Math.max(rows, 1)
      return if cols == self.cols && rows == @height
      @height = rows
      blank_prompt
      fit_screens(cols)
      damage
      emit Event::Resized.new(cols, rows)
    end

    # ---- the view into the history

    # Scrolls the view *lines* rows into the history (up for positive
    # *lines*), between its top and the screen.
    def scroll_view(lines : Int32) : Nil
      list = shown_screen.list
      top = (view_top - lines).clamp(list.first_shown, list.active_top)
      if pin = @view
        list.untrack(pin) rescue nil
        @view = nil
      end
      @view = list.track(Pin.new(list.at(top).page, list.at(top).row, 0)) if top < list.active_top
      damage
    end

    # Returns how many rows the view is scrolled into the history.
    def view_offset : Int32
      shown_screen.list.active_top - view_top
    end

    # Scrolls the view back to the screen.
    def scroll_to_bottom : Nil
      scroll_view(-view_offset) if @view
    end

    # :nodoc:
    # The index of the view's top row in the shown screen's rows.
    def view_top : Int32
      list = shown_screen.list
      return list.active_top unless pin = @view
      list.index(pin.ref).clamp(list.first_shown, list.active_top)
    end

    # :nodoc:
    # Yields each row of the main area's view.
    def each_view_row(& : Int32, Ref ->) : Nil
      list = shown_screen.list
      if pin = @view
        ref = pin.ref
        list.rows.times do |y|
          yield y, ref
          ref = list.offset(ref, 1) || break
        end
      else
        list.rows.times { |y| yield y, list[y] }
      end
    end

    # :nodoc:
    # The screen shown in the main area.
    def shown_screen : Screen
      @modes[Mode::AltScreen] ? @alt : page_screen(@shown)
    end

    # :nodoc:
    # The status line while it is writable, else nil.
    def status_screen : Screen?
      @status if @status_line.writable?
    end

    # :nodoc:
    # Returns and clears whether everything must be drawn again.
    def take_full_damage : Bool
      d = @full_damage
      @full_damage = false
      d
    end

    # :nodoc:
    # Counts the changes, for views to tell when to draw again.
    getter generation : UInt64

    # :nodoc:
    # Sets what runs after the first change since a view last drew.
    def notify=(notify : Proc(Nil)?) : Proc(Nil)?
      @notify = notify
    end

    # The screen of the main area the cursor is on.
    private def main : Screen
      @modes[Mode::AltScreen] ? @alt : @pages[@page]
    end

    private def page_screen(n : Int32) : Screen
      while @pages.size <= n
        @pages << new_screen(@pages[0].cols, @pages[0].rows, 0)
      end
      @pages[n]
    end

    private def each_screen(& : Screen ->) : Nil
      @pages.each { |s| yield s }
      yield @alt
      yield @status
    end

    # Records a change and wakes the view.
    private def touch : Nil
      @generation &+= 1
      @notify.try &.call
    end

    # Records a change that needs everything drawn again.
    private def damage : Nil
      @full_damage = true
      touch
    end

    private def leave_view : Nil
      if pin = @view
        shown_screen.list.untrack(pin) rescue nil
        @pages.each { |s| s.list.untrack(pin) rescue nil }
        @view = nil
      end
    end

    # The text from column *c0* of *from* to column *c1* of *to*.
    private def text_between(list : PageList, from : Ref, c0 : Int32, to : Ref, c1 : Int32) : String
      String.build do |io|
        ref = from
        loop do
          last = ref.same?(to)
          first = ref.same?(from)
          io << row_slice(ref, first ? c0 : 0, last ? c1 : list.cols - 1, trim: !ref.flags.wrapped? || last)
          break if last
          io << '\n' unless ref.flags.wrapped?
          ref = list.offset(ref, 1) || break
        end
      end
    end

    # The text of columns *c0* to *c1* of *ref*, trailing blanks dropped
    # with *trim*.
    private def row_slice(ref : Ref, c0 : Int32, c1 : Int32, trim : Bool = true) : String
      text = String.build do |io|
        (c0..Math.min(c1, ref.page.cols - 1)).each do |x|
          cell = ref[x]
          next if cell.width.tail? || cell.width.head?
          next unless ref.page.text_head?(ref.row, x)
          write_cell(io, ref, x)
        end
      end
      trim ? text.rstrip(' ') : text
    end

    # Writes the text of cell *x* of *ref* to *io*; a part of an inline image
    # is blank.
    private def write_cell(io : IO, ref : Ref, x : Int32) : Nil
      cell = ref[x]
      if cell.blank? || Terminal.placeholder?(cell.rune)
        io << ' '
      elsif text = ref.page.cluster(ref.row, x)
        io << text
      else
        io << cell.rune.unsafe_chr
      end
    end
  end
end

require "./pen"
require "./text"
require "./cursor"
require "./editing"
require "./screens"
require "./colors"
require "./marks"
require "./commands"
require "./contexts"
require "./notification"
require "./images"
require "./image_store"
require "./glyphs"
require "./smooth"
require "./extra_cursors"
require "./host"
require "./selection"
require "./search"
require "./copy_mode"
require "./capture"
require "./replay"
