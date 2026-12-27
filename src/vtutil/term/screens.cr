module VTUtil
  class Terminal
    # Returns the kinds of status line (DECSSDT).
    enum StatusLine
      None
      # The terminal's own; it takes no row here, so a host can show one.
      Indicator
      # A row below the screen to write on (`Terminal#write_status`).
      Writable
    end

    # How deep `#update` blocks are nested.
    @updating = 0
    @saved_modes = {} of Mode => Bool

    # Runs the block and shows all its changes in one frame, even when a frame
    # is drawn meanwhile (synchronized output, mode 2026).
    def update(& : self ->) : Nil
      @updating += 1
      begin
        yield self
      ensure
        @updating -= 1
        @notify.try &.call if @updating == 0
      end
    end

    # Holds back what is shown until `#end_update`, for changes that do not fit
    # in one block; `#update` is safer.
    def begin_update : Nil
      @updating += 1
    end

    # Shows what changed since `#begin_update`.
    def end_update : Nil
      return if @updating == 0
      @updating -= 1
      @notify.try &.call if @updating == 0
    end

    # :nodoc:
    # Whether an `#update` holds back what is shown.
    def updating? : Bool
      @updating > 0
    end

    # Sets or resets *mode*, with what the change brings: `Mode::Origin` homes
    # the cursor, `Mode::LeftRightMargins` off resets the margins,
    # `Mode::AltScreen` is `#alternate_screen=`.
    def set_mode(mode : Mode, on : Bool = true) : Nil
      return if @modes[mode] == on
      return self.alternate_screen = on if mode.alt_screen?
      @modes[mode] = on
      case mode
      when .origin?             then @screen.move_to(0, 0)
      when .reverse_video?      then damage
      when .left_right_margins? then @screen.reset_margins unless on
      when .page_coupling?      then show_page(@page) if on
      end
      touch
    end

    # Saves every mode but `Mode::AltScreen` (XTSAVE).
    def save_modes : Nil
      Mode.each { |mode| save_modes(mode) unless mode.alt_screen? }
    end

    # Saves *modes* (XTSAVE).
    def save_modes(*modes : Mode) : Nil
      modes.each { |mode| @saved_modes[mode] = @modes[mode] }
    end

    # Puts every saved mode back (XTRESTORE).
    def restore_modes : Nil
      @saved_modes.each { |mode, on| set_mode(mode, on) }
    end

    # Puts *modes* back; those never saved stay (XTRESTORE).
    def restore_modes(*modes : Mode) : Nil
      modes.each { |mode| @saved_modes[mode]?.try { |on| set_mode(mode, on) } }
    end

    # Shows or hides the cursor (DECTCEM).
    def cursor_visible=(on : Bool) : Bool
      set_mode(Mode::CursorVisible, on)
      on
    end

    def alternate_screen? : Bool
      @modes[Mode::AltScreen]
    end

    # Shows the alternate screen, which has no history and starts blank, or
    # goes back to the main one as it was, cursor included (mode 1049). Going
    # back removes the alternate screen's images.
    def alternate_screen=(on : Bool) : Bool
      switch_screen(on, cursor: true, clear: on)
      on
    end

    # Shows the alternate screen (*on*) or the main one, as modes 47 and 1047
    # do: the cursor stays where it is unless *cursor*, which saves it on the
    # way in and restores it on the way out, and the alternate screen keeps its
    # text unless *clear*.
    def switch_screen(on : Bool, *, cursor : Bool = false, clear : Bool = false) : Nil
      return if on == @modes[Mode::AltScreen]
      smooth_clear
      leave_view
      below = @pages[@page]
      if on
        below.save_cursor if cursor
        @alt.cursor = below.cursor
        @modes[Mode::AltScreen] = true
        @alt.erase_display(Erase::All.value) if clear
      else
        @alt.erase_display(Erase::All.value) if clear
        below.cursor = @alt.cursor
        @modes[Mode::AltScreen] = false
        below.restore_cursor if cursor
        list = @alt.list
        graphics.delete(&.list.same?(list))
      end
      @extra_cursors.clear
      @screen = @on_status ? @status : main
      @screen.break_cluster
      damage
      emit Event::PointerChanged.new(pointer_shape) unless @pointers.empty? && @alt_pointers.empty?
    end

    # Returns the page the cursor is on, from 0.
    def page : Int32
      @page
    end

    # Returns the page shown, from 0.
    def shown_page : Int32
      @shown
    end

    # Moves the cursor to page *n*, from 0 to one less than `Options#pages`,
    # keeping its position or, with *home*, at the top left (NP, PP, PPA). The
    # page shows when `Mode::PageCoupling` is set. Nothing on the alternate
    # screen and the status line.
    def go_to_page(n : Int32, *, home : Bool = false) : Nil
      return if @modes[Mode::AltScreen] || @on_status
      n = n.clamp(0, @options.pages.clamp(1, 6) - 1)
      return if n == @page
      cursor = @screen.cursor
      @page = n
      @screen = page_screen(n)
      @screen.cursor = cursor
      @screen.move_to(0, 0) if home
      @screen.break_cluster
      smooth_clear
      show_page(n) if @modes[Mode::PageCoupling]
      touch
    end

    # Shows page *n* without moving the cursor to it.
    def show_page(n : Int32) : Nil
      n = n.clamp(0, @options.pages.clamp(1, 6) - 1)
      return if n == @shown
      leave_view
      @shown = n
      damage
    end

    getter status_line = StatusLine::None

    # Sets the kind of status line (DECSSDT); a writable one takes the last
    # row from the screen.
    def status_line=(kind : StatusLine) : StatusLine
      return kind if kind == @status_line
      had = @status_line.writable?
      @status_line = kind
      if !kind.writable? && @on_status
        @on_status = false
        @screen = main
      end
      fit_screens if had != kind.writable?
      damage
      kind
    end

    # Returns whether writing goes to the status line.
    def on_status_line? : Bool
      @on_status
    end

    # Makes writing go to the status line, while it is writable, or back to the
    # screen (DECSASD). `#write_status` does both around a block.
    def on_status_line=(on : Bool) : Bool
      on &&= @status_line.writable?
      return on if on == @on_status
      @on_status = on
      @screen = on ? @status : main
      @screen.break_cluster
      touch
      on
    end

    # Writes in the block go to the status line (DECSASD), which becomes
    # writable; the cursor then goes back where it was.
    #
    # ```
    # term.write_status do |line|
    #   line.carriage_return
    #   line.erase_line
    #   line.write(" 3 files changed")
    # end
    # ```
    def write_status(& : self ->) : Nil
      self.status_line = StatusLine::Writable
      was = @on_status
      @on_status = true
      @screen = @status
      @screen.break_cluster
      begin
        yield self
      ensure
        @on_status = was && @status_line.writable?
        @screen = @on_status ? @status : main
        @screen.break_cluster
        touch
      end
    end

    # Resets the modes, margins, pen, protection, character sets and saved
    # cursor, leaving the text (DECSTR).
    def soft_reset : Nil
      smooth_clear
      {Mode::Insert, Mode::Origin, Mode::LeftRightMargins}.each { |mode| @modes[mode] = false }
      {Mode::CursorVisible, Mode::Autowrap}.each { |mode| @modes[mode] = true }
      each_screen do |screen|
        screen.reset_margins
        cursor = screen.cursor
        cursor.guarded = false
        cursor.charsets = CharsetState.new
        cursor.pending = false
        screen.cursor = cursor
        screen.pen = Style::DEFAULT
        screen.forget_saved_cursor
      end
      @stream_attrs = false
      @pen_stack.clear
      touch
    end

    # Puts the terminal back as it was made: text, history, images, glyphs,
    # colors, modes and everything the host was told (RIS).
    def reset : Nil
      smooth_clear
      stop_copy_mode
      clear_selection
      clear_search
      leave_view
      @running_command = nil
      @image_store.try(&.clear)
      graphics.clear
      @modes.reset
      @saved_modes.clear
      each_screen(&.reset)
      @page = 0
      @shown = 0
      @on_status = false
      @screen = @pages[0]
      self.status_line = StatusLine::None
      @cursor_style = CursorStyle::Default
      @stream_attrs = false
      @pen_stack.clear
      @command_line = nil
      @contexts.clear
      clear_tinted
      @extra_cursors.clear
      @extra_cursor_color = @extra_cursor_text_color = nil
      clear_glyphs
      colors.clear
      reset_host
      damage
    end

    # Sizes the screens for the height, less the status line's row.
    private def fit_screens(cols : Int32 = self.cols) : Nil
      rows = Math.max(@height - (@status_line.writable? ? 1 : 0), 1)
      leave_view
      # Rewrapping moves the selected text without changing it.
      selection?
      @sel_seen = nil
      @pages.each_with_index { |s, i| s.resize(cols, rows, @options.reflow && i == 0) }
      @alt.resize(cols, rows, false)
      @status.resize(cols, 1, false)
      @extra_cursors.clear
      smooth_clear
      check_selection
    end
  end
end
