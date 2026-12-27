module VTUtil
  class Terminal
    # Returns the modes that change how text is written and shown, read and
    # set with `Terminal#mode?` and `Terminal#set_mode`.
    #
    # Each names the escape sequence mode it stands for. Modes that only
    # change what a terminal sends to a program (keyboard, mouse, paste and
    # report encodings) have no counterpart: the host gets typed input
    # events instead.
    enum Mode
      # IRM: writing inserts instead of replacing.
      Insert
      # LNM: line feeds also return to the first column. On by default, unlike
      # in a terminal, where the PTY adds the return.
      Newline
      # DECSCNM: reverse video, foreground and background swapped.
      ReverseVideo
      # DECOM: cursor positions are relative to the margins.
      Origin
      # DECAWM: text wraps at the right margin.
      Autowrap
      # Cursor blinking (mode 12).
      CursorBlink
      # DECTCEM: the cursor shows.
      CursorVisible
      # Backspace at the left margin goes to the end of the row above (mode 45).
      ReverseWrap
      # DECLRMM: left and right margins apply.
      LeftRightMargins
      # The alternate screen shows (modes 47, 1047, 1049).
      AltScreen
      # DECPCCM: the page shown follows the cursor's page.
      PageCoupling
    end

    # :nodoc:
    # The power-on value of each mode.
    POWER_ON = {Mode::Newline, Mode::Autowrap, Mode::CursorVisible, Mode::PageCoupling}

    # :nodoc:
    # The state of every `Mode`.
    class Modes
      @on = StaticArray(Bool, 16).new(false)

      def initialize
        reset
      end

      # Puts every mode back to its power-on value.
      def reset : Nil
        Mode.each { |mode| @on[mode.value] = POWER_ON.includes?(mode) }
      end

      @[AlwaysInline]
      def [](mode : Mode) : Bool
        @on.unsafe_fetch(mode.value)
      end

      def []=(mode : Mode, on : Bool) : Bool
        @on[mode.value] = on
      end
    end
  end
end
