class VTUtil::Emulator
  # The one-line controls: each method calls the terminal's with the parameters
  # it takes, missing ones as 1.
  private macro count_controls(**controls)
    {% for name, call in controls %}
      private def {{ name }}(p : Params) : Nil
        @terminal.{{ call.id }}(p[0, 1])
      end
    {% end %}
  end

  count_controls(
    cuu: :cursor_up, cud: :cursor_down, cuf: :cursor_forward, cub: :cursor_back, cnl: :next_line, cpl: :previous_line,
    hpr: :cursor_forward, vpr: :cursor_down, cht: :tab, cbt: :back_tab,
    ich: :insert_chars, dch: :delete_chars, ech: :erase_chars, il: :insert_lines, dl: :delete_lines,
    decic: :insert_columns, decdc: :delete_columns, rep: :repeat,
    su: :scroll_up, sd: :scroll_down, sl: :scroll_left, sr: :scroll_right,
  )

  # ---- cursor movement

  private def cha(p : Params) : Nil
    @terminal.column = p[0, 1] - 1
  end

  private def hpa(p : Params) : Nil
    cha(p)
  end

  private def vpa(p : Params) : Nil
    @terminal.row = p[0, 1] - 1
  end

  private def cup(p : Params) : Nil
    @terminal.move_to(p[1, 1] - 1, p[0, 1] - 1)
  end

  # ---- editing

  private def ed(p : Params) : Nil
    case p[0]
    when  3 then @terminal.clear_history
    when 22 then @terminal.scroll_out
    else         Terminal::Erase.from_value?(p[0]).try { |what| @terminal.erase_display(what) }
    end
  end

  private def decsed(p : Params) : Nil
    Terminal::Erase.from_value?(p[0]).try { |what| @terminal.erase_display(what, selective: true) }
  end

  private def el(p : Params) : Nil
    Terminal::Erase.from_value?(p[0]).try { |what| @terminal.erase_line(what) }
  end

  private def decsel(p : Params) : Nil
    Terminal::Erase.from_value?(p[0]).try { |what| @terminal.erase_line(what, selective: true) }
  end

  # `CSI Ps + T` (kitty): SD that brings scrolled-off rows back from the
  # history.
  private def sd_history(p : Params) : Nil
    @terminal.scroll_down(p[0, 1], from_history: true)
  end

  # ---- tabs

  private def tbc(p : Params) : Nil
    case p[0]
    when 0 then @terminal.clear_tab
    when 3 then @terminal.clear_tabs
    end
  end

  private def decst8c(p : Params) : Nil
    @terminal.reset_tabs if p[0] == 5
  end

  # ---- margins

  private def decstbm(p : Params) : Nil
    @terminal.set_margins(p[0, 1] - 1, p[1, @terminal.rows] - 1)
  end

  # DECSLRM with left and right margins on, else SCOSC.
  private def decslrm(p : Params) : Nil
    if @terminal.mode?(:left_right_margins)
      @terminal.set_side_margins(p[0, 1] - 1, p[1, @terminal.cols] - 1)
    else
      @terminal.save_cursor
    end
  end

  private def scorc(p : Params) : Nil
    @terminal.restore_cursor
  end

  # ---- pages

  private def np(p : Params) : Nil
    @terminal.go_to_page(@terminal.page + p[0, 1], home: true)
  end

  private def pp(p : Params) : Nil
    @terminal.go_to_page(@terminal.page - p[0, 1], home: true)
  end

  private def ppa(p : Params) : Nil
    @terminal.go_to_page(p[0, 1] - 1)
  end

  private def ppr(p : Params) : Nil
    @terminal.go_to_page(@terminal.page + p[0, 1])
  end

  private def ppb(p : Params) : Nil
    @terminal.go_to_page(@terminal.page - p[0, 1])
  end

  # ---- status line

  private def decssdt(p : Params) : Nil
    Terminal::StatusLine.from_value?(p[0]).try { |kind| @terminal.status_line = kind }
  end

  private def decsasd(p : Params) : Nil
    @terminal.on_status_line = p[0] == 1
  end

  # ---- size requests

  private def decscpp(p : Params) : Nil
    @terminal.request_size(cols: p[0] == 132 ? 132 : 80)
  end

  private def decsnls(p : Params) : Nil
    @terminal.request_size(rows: p[0]) if p[0] > 0
  end

  # ---- rendition and protection

  @scroll_speed = 0

  private def decsca(p : Params) : Nil
    @terminal.protected = p[0] == 1
  end

  private def decscusr(p : Params) : Nil
    Terminal::CursorStyle.from_value?(p[0]).try { |style| @terminal.cursor_style = style }
  end

  # DECSSCLS: the scroll speed, 0 to 9; kept for DECRQSS only.
  private def decsscls(p : Params) : Nil
    @scroll_speed = p[0] if 0 <= p[0] <= 9
  end

  # ---- rectangles

  # The rectangle of parameters *i* to *i* + 3 (top, left, bottom, right); it
  # counts from the margins in origin mode, as the terminal's calls do.
  private def rect(p : Params, i : Int32) : Terminal::Rect
    top, left = p[i, 1], p[i + 1, 1]
    bottom, right = p[i + 2, @terminal.rows], p[i + 3, @terminal.cols]
    Terminal::Rect.new(left - 1, top - 1, right - left + 1, bottom - top + 1)
  end

  private def decfra(p : Params) : Nil
    char = p[0]
    @terminal.fill_rect(char.unsafe_chr, rect(p, 1)) if 32 <= char <= 126 || 160 <= char <= 255
  end

  private def decera(p : Params) : Nil
    @terminal.erase_rect(rect(p, 0))
  end

  private def decsera(p : Params) : Nil
    @terminal.erase_rect(rect(p, 0), selective: true)
  end

  private def deccra(p : Params) : Nil
    @terminal.copy_rect(rect(p, 0), p[6, 1] - 1, p[5, 1] - 1, from_page: p[4, 1] - 1, to_page: p[7, 1] - 1)
  end

  # The flags of the SGR parameters DECRARA flips.
  private RECT_ATTRS = {1 => Attr::Bold, 4 => Attr::Underline, 5 => Attr::Blink, 7 => Attr::Reverse,
                        8 => Attr::Invisible}
  private RECT_ALL = Attr::Bold | Attr::Underline | Attr::Blink | Attr::Reverse | Attr::Invisible

  # DECCARA: SGR 0 takes away bold, underline, blink, reverse and invisible;
  # every other SGR parameter changes the cells as it would the pen (kitty
  # extends it so).
  private def deccara(p : Params) : Nil
    last = Math.max(p.size, 5)
    @terminal.restyle(rect(p, 0)) do |style|
      i = 4
      while i < last
        if (p.raw(i) || 0) == 0
          style = style.copy_with(attr: style.attr & ~(RECT_ALL | Attr::UL_MASK))
          i += 1
        else
          style, step = sgr_step(style, p, i)
          i += step
        end
      end
      style
    end
  end

  private def decrara(p : Params) : Nil
    flip = Attr::None
    each_rect_attr(p) { |n| flip |= n == 0 ? RECT_ALL : (RECT_ATTRS[n]? || Attr::None) }
    @terminal.reverse_attributes(rect(p, 0), flip)
  end

  # Yields the SGR parameters after the rectangle, 0 without any.
  private def each_rect_attr(p : Params, & : Int32 ->) : Nil
    (4...Math.max(p.size, 5)).each { |i| yield p.raw(i) || 0 }
  end

  private def decsace(p : Params) : Nil
    @terminal.stream_attributes = p[0] != 2
  end

  # ---- ESC sequences

  # DECAUPSS: the user-preferred supplemental set.
  @upss = Terminal::Charset::DECSupplemental

  private def decsc : Nil
    @terminal.save_cursor
  end

  private def decrc : Nil
    @terminal.restore_cursor
  end

  private def deckpam : Nil
    @modes[Mode::NumericKeypad] = true
  end

  private def deckpnm : Nil
    @modes[Mode::NumericKeypad] = false
  end

  private def ind : Nil
    @terminal.index
  end

  private def nel : Nil
    @terminal.newline
  end

  private def hts : Nil
    @terminal.set_tab
  end

  private def ri : Nil
    @terminal.reverse_index
  end

  private def ss2 : Nil
    @terminal.single_shift(2)
  end

  private def ss3 : Nil
    @terminal.single_shift(3)
  end

  private def ls2 : Nil
    @terminal.invoke(2)
  end

  private def ls3 : Nil
    @terminal.invoke(3)
  end

  private def ls1r : Nil
    shift_right(1)
  end

  private def ls2r : Nil
    shift_right(2)
  end

  private def ls3r : Nil
    shift_right(3)
  end

  # GR is only reported (DECCIR): in UTF-8 nothing is written through it.
  private def shift_right(g : Int32) : Nil
    charsets = @terminal.charsets
    charsets.gr = g
    @terminal.charsets = charsets
  end

  private def decbi : Nil
    @terminal.back_index
  end

  private def decfi : Nil
    @terminal.forward_index
  end

  private def decid : Nil
    da1(Params.new)
  end

  private def decdhl_top : Nil
    @terminal.line_size = :double_top
  end

  private def decdhl_bottom : Nil
    @terminal.line_size = :double_bottom
  end

  private def decswl : Nil
    @terminal.line_size = :single
  end

  private def decdwl : Nil
    @terminal.line_size = :double_width
  end

  private def decaln : Nil
    @terminal.alignment_test
  end

  private def s7c1t : Nil
    @c1 = false
  end

  private def s8c1t : Nil
    @c1 = @level >= 2
  end

  # ---- resets

  # DECSTR: soft reset.
  private def decstr(p : Params) : Nil
    soft_reset
  end

  private def soft_reset : Nil
    @terminal.soft_reset
    {Mode::KeyboardLock, Mode::NumericKeypad, Mode::CursorKeys}.each { |mode| @modes[mode] = false }
  end

  # RIS: hard reset.
  private def ris : Nil
    reset_modes
    reset_extra_cursors
    reset_clipboard
    @terminal.reset
    @terminal.set_mode(:newline, false)
    @c1 = false
    @level = @options.level.clamp(1, 5)
    @scroll_speed = 0
    @upss = Terminal::Charset::DECSupplemental
    @vt52_need = 0
    reset_reports
    reset_window
    reset_shell
    reset_contexts
    reset_iterm
    reset_keyboard
    reset_kitty
    reset_sixel
    reset_statuses
    reset_notes
    reset_activations
    reset_dnd
    @terminal.clear_glyphs
    mouse_reset
    @shift_to_program = false
  end

  # DECSCL: conformance level and 7- or 8-bit replies; a soft reset.
  private def decscl(p : Params) : Nil
    level = p[0, 65]
    return unless 61 <= level <= 65
    soft_reset
    @level = level - 60
    @c1 = @level >= 2 && p[1] != 1
  end
end
