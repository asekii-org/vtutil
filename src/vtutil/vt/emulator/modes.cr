class VTUtil::Emulator
  # Returns the modes of programs that change what they are sent or how their
  # output is read; `Terminal::Mode` has those that change how text is written
  # and shown. `#mode?` reads both.
  enum Mode
    # KAM (2): the keyboard is locked.
    KeyboardLock
    # SRM (12): no local echo; reset, typed input also shows.
    SendReceive
    # LNM (20): LF, VT and FF also return; Return sends CR LF.
    Newline
    # DECCKM (?1): cursor keys send application sequences.
    CursorKeys
    # DECANM (?2): ANSI mode; reset, the terminal is a VT52.
    Ansi
    # DECCOLM (?3): 132 columns.
    Columns132
    # DECSCLM (?4): smooth scrolling.
    SmoothScroll
    # DECARM (?8): held keys repeat.
    Autorepeat
    # (?9): mouse presses are reported (X10).
    MouseX10
    # DECPFF (?18): print form feed.
    PrintFormFeed
    # DECPEX (?19): print extent is the whole screen.
    PrintExtent
    # (?40): DECCOLM may change the columns.
    AllowColumns
    # DECNRCM (?42): national replacement character sets.
    NationalCharsets
    # DECHCCM (?60): horizontal cursor coupling.
    HorizontalCoupling
    # DECVCCM (?61): vertical cursor coupling.
    VerticalCoupling
    # DECNKM (?66): the keypad sends application sequences.
    NumericKeypad
    # DECBKM (?67): Backspace sends BS instead of DEL.
    BackarrowKey
    # DECKBUM (?68): the keyboard is used for data processing.
    KeyboardUsage
    # DECXRLM (?73): transmit rate limiting.
    TransmitRateLimit
    # DECSDM (?80): sixel images go to the top left and do not scroll.
    SixelDisplay
    # DECKPM (?81): keys send position reports.
    KeyPosition
    # DECNCSM (?95): DECCOLM does not clear the screen.
    NoClearOnColumns
    # DECRLCM (?96): the cursor goes right to left.
    RightToLeftCopy
    # DECCRTSM (?97): CRT saver.
    CrtSaver
    # DECARSM (?98): automatic resize.
    AutoResize
    # DECMCM (?99): modem control.
    ModemControl
    # DECAAM (?100): automatic answerback.
    AutoAnswerback
    # DECCANSM (?101): conceal answerback message.
    ConcealAnswerback
    # DECNULM (?102): NUL is ignored.
    IgnoreNull
    # DECHDPXM (?103): half duplex.
    HalfDuplex
    # DECESKM (?104): secondary keyboard language.
    SecondaryKeyboard
    # DECOSCNM (?106): overscan.
    Overscan
    # (?1000): mouse presses and releases are reported.
    MouseButtons
    # (?1002): mouse motion with a button held is reported.
    MouseDrag
    # (?1003): all mouse motion is reported.
    MouseMotion
    # (?1004): focus changes are reported.
    FocusEvents
    # (?1005): mouse reports in UTF-8.
    MouseUtf8
    # (?1006): mouse reports in SGR form.
    MouseSgr
    # (?1007): the wheel sends cursor keys on the alternate screen.
    AlternateScroll
    # (?1015): mouse reports in urxvt form.
    MouseUrxvt
    # (?1016): mouse reports in SGR form with pixel positions; the
    # pointer leaving is reported too.
    MouseSgrPixels
    # (?1070): each sixel image starts from the default color registers;
    # reset, images share theirs.
    SixelPrivateColors
    # (?2004): pastes are bracketed.
    BracketedPaste
    # (?2026): output is held back until the update ends.
    SynchronizedOutput
    # (?2031): color scheme changes are reported (`CSI ? 997 ; 1|2 n`).
    ColorSchemeReports
    # (?2033): the window being shown or hidden is reported
    # (`CSI ? 999 ; 1|2 n`).
    VisibilityReports
    # (?2048): size changes are reported in band (`CSI 48 ; … t`).
    InBandResize
    # (?2501): the program asks for bidirectional text to be laid out
    # automatically.
    BidiAutodetect
    # (?5522): pastes go through the extended clipboard protocol (OSC 5522).
    PasteEvents
    # (?5523): detailed mouse reports (kitty): serials, pixel positions,
    # held buttons, times, click counts, scroll details, enter and leave.
    MouseDetailed
    # (?737769, foot; ?8441, RLogin): keys go through the input method
    # (`Terminal#input_method?`); off, they arrive as typed.
    InputMethod
    # (?8452): after a sixel image the cursor goes right of it on its
    # last row, not below it.
    SixelCursorRight
    # (?19997): the terminal handles the interrupt, quit and suspend keys
    # itself instead of the program.
    TermiosSignals
  end

  # A mode by its *number*, DEC private with *dec*: its *target*, whether one of
  # the emulator's is *on* at power-on, and whether it is *fixed*, only reported.
  private record ModeInfo, number : Int32, dec : Bool, target : Mode | Terminal::Mode, on : Bool = false,
    fixed : Bool = false

  # Modes 47, 1047, 1048 and 1049 switch screens and are handled on their own.
  private MODES = [
    ModeInfo.new(2, false, Mode::KeyboardLock),
    ModeInfo.new(4, false, Terminal::Mode::Insert),
    ModeInfo.new(12, false, Mode::SendReceive, on: true),
    ModeInfo.new(20, false, Mode::Newline),
    ModeInfo.new(1, true, Mode::CursorKeys),
    ModeInfo.new(2, true, Mode::Ansi, on: true),
    ModeInfo.new(3, true, Mode::Columns132),
    ModeInfo.new(4, true, Mode::SmoothScroll),
    ModeInfo.new(5, true, Terminal::Mode::ReverseVideo),
    ModeInfo.new(6, true, Terminal::Mode::Origin),
    ModeInfo.new(7, true, Terminal::Mode::Autowrap),
    ModeInfo.new(8, true, Mode::Autorepeat, on: true),
    ModeInfo.new(9, true, Mode::MouseX10),
    ModeInfo.new(12, true, Terminal::Mode::CursorBlink),
    ModeInfo.new(18, true, Mode::PrintFormFeed),
    ModeInfo.new(19, true, Mode::PrintExtent, on: true),
    ModeInfo.new(25, true, Terminal::Mode::CursorVisible),
    ModeInfo.new(40, true, Mode::AllowColumns, on: true),
    ModeInfo.new(42, true, Mode::NationalCharsets),
    ModeInfo.new(45, true, Terminal::Mode::ReverseWrap),
    ModeInfo.new(60, true, Mode::HorizontalCoupling),
    ModeInfo.new(61, true, Mode::VerticalCoupling, on: true),
    ModeInfo.new(64, true, Terminal::Mode::PageCoupling),
    ModeInfo.new(66, true, Mode::NumericKeypad),
    ModeInfo.new(67, true, Mode::BackarrowKey),
    ModeInfo.new(68, true, Mode::KeyboardUsage, fixed: true),
    ModeInfo.new(69, true, Terminal::Mode::LeftRightMargins),
    ModeInfo.new(73, true, Mode::TransmitRateLimit, fixed: true),
    ModeInfo.new(80, true, Mode::SixelDisplay),
    ModeInfo.new(81, true, Mode::KeyPosition, fixed: true),
    ModeInfo.new(95, true, Mode::NoClearOnColumns),
    ModeInfo.new(96, true, Mode::RightToLeftCopy),
    ModeInfo.new(97, true, Mode::CrtSaver, fixed: true),
    ModeInfo.new(98, true, Mode::AutoResize),
    ModeInfo.new(99, true, Mode::ModemControl, fixed: true),
    ModeInfo.new(100, true, Mode::AutoAnswerback),
    ModeInfo.new(101, true, Mode::ConcealAnswerback),
    ModeInfo.new(102, true, Mode::IgnoreNull, on: true),
    ModeInfo.new(103, true, Mode::HalfDuplex, fixed: true),
    ModeInfo.new(104, true, Mode::SecondaryKeyboard, fixed: true),
    ModeInfo.new(106, true, Mode::Overscan, fixed: true),
    ModeInfo.new(1000, true, Mode::MouseButtons),
    ModeInfo.new(1002, true, Mode::MouseDrag),
    ModeInfo.new(1003, true, Mode::MouseMotion),
    ModeInfo.new(1004, true, Mode::FocusEvents),
    ModeInfo.new(1005, true, Mode::MouseUtf8),
    ModeInfo.new(1006, true, Mode::MouseSgr),
    ModeInfo.new(1007, true, Mode::AlternateScroll, on: true),
    ModeInfo.new(1015, true, Mode::MouseUrxvt),
    ModeInfo.new(1016, true, Mode::MouseSgrPixels),
    ModeInfo.new(1049, true, Terminal::Mode::AltScreen),
    ModeInfo.new(1070, true, Mode::SixelPrivateColors, on: true),
    ModeInfo.new(2004, true, Mode::BracketedPaste),
    ModeInfo.new(2026, true, Mode::SynchronizedOutput),
    ModeInfo.new(2031, true, Mode::ColorSchemeReports),
    ModeInfo.new(2033, true, Mode::VisibilityReports),
    ModeInfo.new(2048, true, Mode::InBandResize),
    ModeInfo.new(2501, true, Mode::BidiAutodetect),
    ModeInfo.new(5522, true, Mode::PasteEvents),
    ModeInfo.new(5523, true, Mode::MouseDetailed),
    ModeInfo.new(8441, true, Mode::InputMethod, on: true),
    ModeInfo.new(8452, true, Mode::SixelCursorRight),
    ModeInfo.new(737769, true, Mode::InputMethod, on: true),
    ModeInfo.new(19997, true, Mode::TermiosSignals),
  ]
  private MODES_BY_NUMBER = MODES.to_h { |info| { {info.number, info.dec}, info } }

  # Private modes XTSAVE without parameters leaves out: their change moves the
  # cursor, clears or resizes the screen.
  private UNSAVED = {Mode::Ansi, Mode::Columns132, Mode::SynchronizedOutput, Terminal::Mode::Origin,
                     Terminal::Mode::LeftRightMargins, Terminal::Mode::PageCoupling}

  # How long a program may hold back its output (mode 2026).
  private UPDATE_LIMIT = 1.second

  # The state of every `Mode`.
  private struct Modes
    @on = StaticArray(Bool, 64).new(false)

    def initialize
      reset
    end

    # Puts every mode back to its power-on value.
    def reset : Nil
      MODES.each do |info|
        mode = info.target
        @on[mode.value] = info.on if mode.is_a?(Mode)
      end
    end

    @[AlwaysInline]
    def [](mode : Mode) : Bool
      @on.unsafe_fetch(mode.value)
    end

    def []=(mode : Mode, on : Bool) : Bool
      @on[mode.value] = on
    end
  end

  @modes = Modes.new
  # The emulator's private modes XTSAVE saved, by number; the terminal saves
  # its own.
  @saved_modes = {} of Int32 => Bool
  # When the update that holds back output began.
  @update_at : Time::Instant? = nil

  # Returns whether *mode* is set.
  def mode?(mode : Mode) : Bool
    @modes[mode]
  end

  # :ditto:
  def mode?(mode : Terminal::Mode) : Bool
    @terminal.mode?(mode)
  end

  # :nodoc:
  # Shows what the program holds back (mode 2026) once it did so for too long;
  # returns the milliseconds left until then, nil when it holds back nothing.
  def expire_update : Float64?
    return unless at = @update_at
    left = (UPDATE_LIMIT - (Time.instant - at)).total_milliseconds
    return left if left > 0
    set_mode(2026, true, false)
    nil
  end

  private def sm(p : Params) : Nil
    p.each_wide { |n| set_mode(n, false, true) }
  end

  private def rm(p : Params) : Nil
    p.each_wide { |n| set_mode(n, false, false) }
  end

  private def decset(p : Params) : Nil
    p.each_wide { |n| set_mode(n, true, true) }
  end

  private def decrst(p : Params) : Nil
    p.each_wide { |n| set_mode(n, true, false) }
  end

  # XTSAVE: saves the private modes given, every side-effect-free one
  # without parameters.
  private def xtsave(p : Params) : Nil
    if p.empty?
      MODES.each { |info| save_mode(info) if info.dec && !info.fixed && !UNSAVED.includes?(info.target) }
    else
      p.each_wide { |n| MODES_BY_NUMBER[{n, true}]?.try { |info| save_mode(info) } }
    end
  end

  # XTRESTORE: restores the private modes given, all saved ones without
  # parameters.
  private def xtrestore(p : Params) : Nil
    if p.empty?
      @terminal.restore_modes
      @saved_modes.each { |n, on| set_mode(n, true, on) }
    else
      p.each_wide do |n|
        next unless info = MODES_BY_NUMBER[{n, true}]?
        target = info.target
        if target.is_a?(Terminal::Mode)
          @terminal.restore_modes(target)
        else
          @saved_modes[n]?.try { |on| set_mode(n, true, on) }
        end
      end
    end
  end

  private def save_mode(info : ModeInfo) : Nil
    target = info.target
    if target.is_a?(Terminal::Mode)
      @terminal.save_modes(target)
    else
      @saved_modes[info.number] = @modes[target]
    end
  end

  private def set_mode(n : Int32, dec : Bool, on : Bool) : Nil
    if dec
      case n
      when 47, 1047 then return @terminal.switch_screen(on, clear: n == 1047 && !on)
      when 1048     then return on ? @terminal.save_cursor : @terminal.restore_cursor
      when 1049     then return @terminal.alternate_screen = on
      end
    end
    return unless info = MODES_BY_NUMBER[{n, dec}]?
    return if info.fixed
    mode = info.target
    return @terminal.set_mode(mode, on) if mode.is_a?(Terminal::Mode)
    return if @modes[mode] == on
    return if mode.columns132? && !@modes[Mode::AllowColumns]
    @modes[mode] = on
    mode_changed(mode, on)
  end

  # What the change of an emulator's mode brings.
  private def mode_changed(mode : Mode, on : Bool) : Nil
    case mode
    when .columns132? then columns_changed(on)
    when .mouse_x10?, .mouse_buttons?, .mouse_drag?, .mouse_motion?
      # One tracking mode at a time.
      TRACKING.each { |other| @modes[other] = false unless other == mode } if on
      mouse_reset(on && @modes[Mode::MouseDetailed])
    when .mouse_detailed?       then mouse_reset(on)
    when .color_scheme_reports? then @dark = dark?
    when .visibility_reports?   then visibility_report if on
    when .in_band_resize?       then size_report if on
    when .synchronized_output?  then hold_update(on)
    when .input_method?         then @terminal.input_method = on
    end
  end

  private def hold_update(on : Bool) : Nil
    if on
      @update_at = Time.instant
      @terminal.begin_update
    else
      @update_at = nil
      @terminal.end_update
    end
  end

  # Pending mode (`DCS = 1 s` begins, `DCS = 2 s` ends): the older form
  # of synchronized output (mode 2026).
  private def pending_mode(n : Int32) : Nil
    set_mode(2026, true, n == 1) if n.in?(1, 2)
  end

  # DECCOLM: 80 or 132 columns, asked of the host; clears the screen unless
  # DECNCSM.
  private def columns_changed(wide : Bool) : Nil
    @terminal.request_size(cols: wide ? 132 : 80)
    @terminal.reset_margins
    @terminal.erase_display(:all) unless @modes[Mode::NoClearOnColumns]
    @terminal.move_to(0, 0)
  end

  private def reset_modes : Nil
    hold_update(false) if @modes[Mode::SynchronizedOutput]
    @modes.reset
    @saved_modes.clear
  end

  # ---- DECRQM

  private def decrqm(p : Params) : Nil
    mode_report(p.wide(0), false)
  end

  private def decrqm_dec(p : Params) : Nil
    mode_report(p.wide(0), true)
  end

  private def mode_report(n : Int32, dec : Bool) : Nil
    state = if dec && n.in?(47, 1047, 1049)
              @terminal.alternate_screen? ? 1 : 2
            elsif dec && n == 1048
              2
            elsif dec && n.in?(1036, 1039, 2027) # Alt sends ESC, grapheme clusters: always on
              3
            elsif info = MODES_BY_NUMBER[{n, dec}]?
              (mode?(info.target) ? 1 : 2) + (info.fixed ? 2 : 0)
            else
              0
            end
    csi_reply { |io| io << (dec ? "?" : "") << n << ';' << state << "$y" }
  end
end
