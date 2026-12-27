module VTUtil
  class Terminal
    # Returns the cursor styles of DECSCUSR.
    enum CursorStyle
      # The host's choice.
      Default
      BlinkingBlock
      SteadyBlock
      BlinkingUnderline
      SteadyUnderline
      BlinkingBar
      SteadyBar

      # Returns whether the style blinks; `Default` follows
      # `Mode::CursorBlink`.
      def blinking? : Bool
        blinking_block? || blinking_underline? || blinking_bar?
      end
    end

    # Returns whether the last column was just written: the next character goes
    # to the next row.
    def wrap_pending? : Bool
      @screen.cursor.pending?
    end

    # Sets whether the next character goes to the next row first, as when
    # restoring a cursor from a report.
    def wrap_pending=(on : Bool) : Bool
      cursor = @screen.cursor
      cursor.pending = on
      @screen.cursor = cursor
      on
    end

    # Returns the cursor style (DECSCUSR).
    getter cursor_style = CursorStyle::Default

    # Sets the cursor style (DECSCUSR).
    def cursor_style=(style : CursorStyle) : CursorStyle
      @cursor_style = style
      @extra_cursors.empty? ? touch : damage
      style
    end

    # Moves the cursor to column *x*, row *y* (CUP); with `Mode::Origin`
    # they count from the margins. Positions past the edges stop at them.
    def move_to(x : Int32, y : Int32) : Nil
      @screen.move_to(x, y)
      touch
    end

    # Moves the cursor to column *x* of its row (CHA, HPA).
    def column=(x : Int32) : Int32
      @screen.column_to(x)
      touch
      x
    end

    # Moves the cursor to row *y*, keeping its column (VPA).
    def row=(y : Int32) : Int32
      @screen.row_to(y)
      touch
      y
    end

    # Moves the cursor *n* rows up, stopping at the top margin (CUU).
    def cursor_up(n : Int32 = 1) : Nil
      @screen.up(Math.max(n, 1))
      touch
    end

    # Moves the cursor *n* rows down, stopping at the bottom margin (CUD,
    # VPR).
    def cursor_down(n : Int32 = 1) : Nil
      @screen.down(Math.max(n, 1))
      touch
    end

    # Moves the cursor *n* columns right, stopping at the right margin (CUF,
    # HPR).
    def cursor_forward(n : Int32 = 1) : Nil
      @screen.forward(Math.max(n, 1))
      touch
    end

    # Moves the cursor *n* columns left, stopping at the left margin (CUB).
    def cursor_back(n : Int32 = 1) : Nil
      @screen.back(Math.max(n, 1))
      touch
    end

    # Moves the cursor to the start of the row *n* rows down (CNL).
    def next_line(n : Int32 = 1) : Nil
      @screen.down(Math.max(n, 1))
      @screen.carriage_return
      touch
    end

    # Moves the cursor to the start of the row *n* rows up (CPL).
    def previous_line(n : Int32 = 1) : Nil
      @screen.up(Math.max(n, 1))
      @screen.carriage_return
      touch
    end

    # Moves the cursor to the left margin (CR).
    def carriage_return : Nil
      @screen.carriage_return
      touch
    end

    # Moves the cursor back a column (BS); with `Mode::ReverseWrap` and
    # `Mode::Autowrap` it goes from the left margin to the end of the row
    # above.
    def backspace : Nil
      @screen.backspace
      touch
    end

    # Moves the cursor down a row, scrolling the region up at the bottom
    # margin (IND).
    def index : Nil
      @screen.index
      touch
    end

    # Moves the cursor up a row, scrolling the region down at the top
    # margin (RI).
    def reverse_index : Nil
      @screen.reverse_index
      touch
    end

    # Moves the cursor to the start of the next row, scrolling at the
    # bottom margin (NEL).
    def newline : Nil
      @screen.index
      @screen.carriage_return
      touch
    end

    # Moves the cursor a column left, scrolling the region right at the
    # left margin (DECBI).
    def back_index : Nil
      @screen.back_index
      touch
    end

    # Moves the cursor a column right, scrolling the region left at the
    # right margin (DECFI).
    def forward_index : Nil
      @screen.forward_index
      touch
    end

    # Moves the cursor to the *n*th next tab stop (HT, CHT).
    def tab(n : Int32 = 1) : Nil
      @screen.tab(Math.max(n, 1))
      touch
    end

    # Moves the cursor to the *n*th tab stop before it (CBT).
    def back_tab(n : Int32 = 1) : Nil
      @screen.back_tab(Math.max(n, 1))
      touch
    end

    # Sets a tab stop at the cursor's column (HTS).
    def set_tab : Nil
      @screen.set_tab
    end

    # Clears the tab stop at the cursor's column (TBC 0).
    def clear_tab : Nil
      @screen.clear_tab
    end

    # Clears every tab stop (TBC 3).
    def clear_tabs : Nil
      @screen.clear_tabs
    end

    # Sets a tab stop every *every* columns and no others (DECST8C sets
    # every 8).
    def reset_tabs(every : Int32 = 8) : Nil
      @screen.reset_tabs(Math.max(every, 1))
    end

    # Returns the columns of the tab stops.
    def tab_stops : Array(Int32)
      @screen.tab_stops
    end

    # Sets the tab stops to *stops*, columns outside the screen dropped.
    def tab_stops=(stops : Enumerable(Int32)) : Enumerable(Int32)
      @screen.tab_stops = stops
      stops
    end

    # Saves the cursor, the pen, the hyperlink, protection, character sets
    # and `Mode::Origin` (DECSC).
    def save_cursor : Nil
      @screen.save_cursor
    end

    # Takes back what `#save_cursor` saved, else homes the cursor with the
    # default pen (DECRC).
    def restore_cursor : Nil
      @screen.restore_cursor
      touch
    end
  end
end
