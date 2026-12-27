module VTUtil
  class Terminal
    # Returns what an erase covers, from the cursor (`#erase_line`,
    # `#erase_display`).
    enum Erase
      # From the cursor to the end, the cursor's cell included.
      ToEnd
      # From the start to the cursor, the cursor's cell included.
      ToStart
      # All of it.
      All
    end

    # Returns the size of a row (DECSWL, DECDWL, DECDHL).
    enum LineSize
      Single
      DoubleWidth
      # The top half of double height text.
      DoubleTop
      # The bottom half of double height text.
      DoubleBottom
    end

    # Returns a rectangle of cells: *width* x *height* from column *x*, row
    # *y*.
    record Rect, x : Int32, y : Int32, width : Int32, height : Int32

    # The attributes `#change_attributes` and `#reverse_attributes` change
    # (DECCARA, DECRARA).
    private RECT_ATTRS = Attr::Bold | Attr::UL_MASK | Attr::Blink | Attr::Reverse | Attr::Invisible

    # Whether rectangle attribute changes cover the text stream (DECSACE).
    @stream_attrs = false

    # Inserts *n* blank cells at the cursor, moving the rest of the row
    # right (ICH).
    def insert_chars(n : Int32 = 1) : Nil
      @screen.insert_chars(Math.max(n, 1))
      touch
    end

    # Deletes *n* cells at the cursor, moving the rest of the row left
    # (DCH).
    def delete_chars(n : Int32 = 1) : Nil
      @screen.delete_chars(Math.max(n, 1))
      touch
    end

    # Erases *n* cells from the cursor on (ECH).
    def erase_chars(n : Int32 = 1) : Nil
      @screen.erase_chars(Math.max(n, 1))
      touch
    end

    # Inserts *n* blank rows at the cursor inside the scroll region (IL).
    def insert_lines(n : Int32 = 1) : Nil
      @screen.insert_lines(Math.max(n, 1))
      touch
    end

    # Deletes *n* rows at the cursor inside the scroll region (DL).
    def delete_lines(n : Int32 = 1) : Nil
      @screen.delete_lines(Math.max(n, 1))
      touch
    end

    # Inserts *n* blank columns at the cursor inside the margins (DECIC).
    def insert_columns(n : Int32 = 1) : Nil
      @screen.insert_columns(Math.max(n, 1))
      touch
    end

    # Deletes *n* columns at the cursor inside the margins (DECDC).
    def delete_columns(n : Int32 = 1) : Nil
      @screen.delete_columns(Math.max(n, 1))
      touch
    end

    # Erases the cursor's row, or the part *what* says (EL); *selective*
    # spares protected text (DECSEL).
    def erase_line(what : Erase = Erase::ToEnd, *, selective : Bool = false) : Nil
      @screen.erase_line(what.value, selective: selective)
      touch
    end

    # Erases the screen, or the part *what* says (ED); *selective* spares
    # protected text (DECSED). Erasing all of it also removes the images on
    # the screen.
    def erase_display(what : Erase = Erase::ToEnd, *, selective : Bool = false) : Nil
      if what.all? && !selective
        list = @screen.list
        erase_tints(list.active_top, Int32::MAX)
      end
      @screen.erase_display(what.value, selective: selective)
      remove_screen_images if what.all? && !selective
      touch
    end

    # Moves the screen's text into the history, then erases the screen
    # (ED 22): clearing without losing what was shown.
    def scroll_out : Nil
      @screen.scroll_out
      @screen.erase_display(2)
      remove_screen_images
      touch
    end

    # Removes the history and its images (ED 3).
    def clear_history : Nil
      list = @screen.list
      erase_tints(list.first_shown, list.active_top - 1) if list.active_top > list.first_shown
      @screen.clear_history
      graphics.delete { |pl| pl.list.same?(list) && pl.index < list.active_top }
      damage
    end

    # Scrolls the scroll region up *n* rows; rows leaving the top of the
    # screen go to the history (SU).
    def scroll_up(n : Int32 = 1) : Nil
      @screen.scroll_up(Math.max(n, 1))
      touch
    end

    # Scrolls the scroll region down *n* rows (SD); with *from_history* on
    # the main screen the rows coming in at the top come back from the
    # history (`CSI + T`).
    def scroll_down(n : Int32 = 1, *, from_history : Bool = false) : Nil
      if from_history && !@modes[Mode::AltScreen]
        @screen.scroll_down_from_history(Math.max(n, 1))
      else
        @screen.scroll_down(Math.max(n, 1))
      end
      touch
    end

    # Scrolls the region inside the margins *n* columns left (SL).
    def scroll_left(n : Int32 = 1) : Nil
      @screen.scroll_left(Math.max(n, 1))
      touch
    end

    # Scrolls the region inside the margins *n* columns right (SR).
    def scroll_right(n : Int32 = 1) : Nil
      @screen.scroll_right(Math.max(n, 1))
      touch
    end

    # Returns the top and bottom margins, the rows of the scroll region.
    def margins : {Int32, Int32}
      {@screen.top, @screen.bottom}
    end

    # Sets the scroll region to rows *top* to *bottom* and homes the cursor
    # (DECSTBM); nothing when *bottom* is not below *top*.
    def set_margins(top : Int32, bottom : Int32) : Nil
      @screen.set_margins(top, bottom)
      touch
    end

    def side_margins : {Int32, Int32}
      @screen.lr_margins
    end

    # Sets the left and right margins to columns *left* to *right*, turning
    # `Mode::LeftRightMargins` on, and homes the cursor (DECSLRM).
    def set_side_margins(left : Int32, right : Int32) : Nil
      @modes[Mode::LeftRightMargins] = true
      @screen.set_lr_margins(left, right)
      touch
    end

    # Puts the margins back at the edges of the screen.
    def reset_margins : Nil
      @screen.reset_margins
      touch
    end

    # Returns the size of the cursor's row.
    def line_size : LineSize
      flags = @screen.ref(@screen.cursor.y).flags
      if flags.double_top?
        LineSize::DoubleTop
      elsif flags.double_bottom?
        LineSize::DoubleBottom
      elsif flags.double_width?
        LineSize::DoubleWidth
      else
        LineSize::Single
      end
    end

    # Sets the size of the cursor's row (DECSWL, DECDWL, DECDHL); a double
    # size row holds half the columns, and loses the cells past them.
    def line_size=(size : LineSize) : LineSize
      @screen.line_size = case size
                          in .single?        then RowFlags::None
                          in .double_width?  then RowFlags::DoubleWidth
                          in .double_top?    then RowFlags::DoubleTop
                          in .double_bottom? then RowFlags::DoubleBottom
                          end
      touch
      size
    end

    # Fills the screen with `E` for adjusting it (DECALN).
    def alignment_test : Nil
      @screen.align_test
      touch
    end

    # Fills *rect* with *char* in the pen's style (DECFRA).
    def fill_rect(char : Char, rect : Rect) : Nil
      return unless area = area(rect)
      t, l, b, r = area
      @screen.fill_rect(char.ord.to_u32, t, l, b, r)
      touch
    end

    # Erases *rect* (DECERA); *selective* spares protected text (DECSERA).
    def erase_rect(rect : Rect, *, selective : Bool = false) : Nil
      return unless area = area(rect)
      t, l, b, r = area
      @screen.erase_rect(t, l, b, r, selective: selective)
      touch
    end

    # Copies *rect* of page *from_page* to column *x*, row *y* of page
    # *to_page* (DECCRA); pages count from 0, the cursor's page by default.
    def copy_rect(rect : Rect, x : Int32, y : Int32, *, from_page : Int32? = nil, to_page : Int32? = nil) : Nil
      return unless area = area(rect)
      t, l, b, r = area
      src = page_for(from_page)
      dst = page_for(to_page)
      dt, dl = @modes[Mode::Origin] ? {y + @screen.top, x + @screen.left} : {y, x}
      return unless 0 <= dt < dst.rows && 0 <= dl < dst.cols
      dst.copy_rect(src, t, l, b, r, dt, dl)
      touch
    end

    # Returns whether `#change_attributes`, `#restyle` and
    # `#reverse_attributes` cover the text from the rectangle's first cell to
    # its last, as it wraps, instead of the rectangle (DECSACE); the last cell
    # may then lie left of the first, a width of 0 or less.
    def stream_attributes? : Bool
      @stream_attrs
    end

    # Makes `#change_attributes`, `#restyle` and `#reverse_attributes` cover
    # the text (see `#stream_attributes?`).
    def stream_attributes=(on : Bool) : Bool
      @stream_attrs = on
    end

    # Sets the attributes *set* and clears *clear* in *rect* (DECCARA);
    # only bold, the underline, blink, reverse and invisible change.
    def change_attributes(rect : Rect, *, set : Attr = Attr::None, clear : Attr = Attr::None) : Nil
      return unless area = area(rect, @stream_attrs)
      t, l, b, r = area
      clear &= RECT_ATTRS
      set &= RECT_ATTRS & ~clear
      set = set.with_underline(UnderlineStyle::Single) if set.underline? && set.underline_style.none?
      @screen.change_attrs(t, l, b, r, set, clear, Attr::None, @stream_attrs)
      touch
    end

    # Gives each cell of *rect* the style the block returns for its own
    # (DECCARA with any SGR, as kitty extends it); see `#stream_attributes?`.
    #
    # ```
    # term.restyle(VTUtil::Terminal::Rect.new(0, 0, 10, 2)) { |style| style.copy_with(bg: 4_u32) }
    # ```
    def restyle(rect : Rect, & : Style -> Style) : Nil
      return unless area = area(rect, @stream_attrs)
      t, l, b, r = area
      @screen.restyle(t, l, b, r, @stream_attrs) { |style| yield style }
      touch
    end

    # Flips the attributes *flip* in *rect* (DECRARA); only bold,
    # underline, blink, reverse and invisible change.
    def reverse_attributes(rect : Rect, flip : Attr) : Nil
      return unless area = area(rect, @stream_attrs)
      t, l, b, r = area
      flip &= Attr::Bold | Attr::Underline | Attr::Blink | Attr::Reverse | Attr::Invisible
      @screen.change_attrs(t, l, b, r, Attr::None, Attr::None, flip, @stream_attrs)
      touch
    end

    # *rect* as inclusive top, left, bottom and right rows and columns of
    # the screen, clamped to it (and to the margins with `Mode::Origin`);
    # nil when empty.
    private def area(rect : Rect, stream : Bool = false) : {Int32, Int32, Int32, Int32}?
      return if rect.height <= 0 || (rect.width <= 0 && !stream)
      s = @screen
      if @modes[Mode::Origin]
        t = (rect.y + s.top).clamp(s.top, s.bottom)
        l = (rect.x + s.left).clamp(s.left, s.right)
        b = (rect.y + rect.height - 1 + s.top).clamp(s.top, s.bottom)
        r = (rect.x + rect.width - 1 + s.left).clamp(s.left, s.right)
      else
        t = rect.y.clamp(0, s.rows - 1)
        l = rect.x.clamp(0, s.cols - 1)
        b = (rect.y + rect.height - 1).clamp(0, s.rows - 1)
        r = (rect.x + rect.width - 1).clamp(0, s.cols - 1)
      end
      {t, l, b, r} if t <= b && (l <= r || (stream && t < b))
    end

    # The screen of page *n*, the cursor's when nil or while the alternate
    # screen or status line is written.
    private def page_for(n : Int32?) : Screen
      return @screen if n.nil? || @modes[Mode::AltScreen] || @on_status
      page_screen(n.clamp(0, @options.pages.clamp(1, 6) - 1))
    end

    private def remove_screen_images : Nil
      list = @screen.list
      graphics.delete { |pl| pl.list.same?(list) && pl.index >= list.active_top }
    end
  end
end
