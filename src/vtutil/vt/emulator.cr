require "../term"
require "./parser"
require "./drag"

module VTUtil
  # Drives a `VTUtil::Terminal` by the escape sequences a program writes, and
  # turns keys, pastes, the mouse and its reports into what the program reads.
  #
  # ```
  # term = VTUtil::Terminal.new(80, 24)
  # emulator = VTUtil::Emulator.new(term)
  # emulator.feed("\e[1mhello\r\n\e[6n")
  # term.row_text(0)                 # => "hello"
  # String.new(emulator.take_output) # => "\e[2;1R"
  # ```
  #
  # The terminal can still be used directly, between two calls of `#feed`. Call
  # an emulator only from the thread its terminal is used on.
  class Emulator
    # Returns the settings of an emulator: *name* and *version* tell programs
    # which terminal they run in (XTVERSION), *answerback* is what ENQ sends,
    # *level* the conformance level at power-on (1: VT100 to 5: VT500).
    #
    # *read_clipboard* lets programs read the clipboard, *report_titles* lets
    # them read the title and *file_transfer* lets them ask to send and read
    # files (see `FileTransfer`), *open_urls* lets them ask to open URLs after
    # a key press or click (`#on_open_url`); all are off, as a program could
    # be output of a stranger's. *glyphs* answers the glyph protocol (vector glyphs a
    # program registers); turn it off for a terminal no view draws.
    record Options, name : String = "vtutil", version : String = VERSION, answerback : String = "",
      level : Int32 = 5, read_clipboard : Bool = false, report_titles : Bool = false,
      file_transfer : Bool = false, open_urls : Bool = false, glyphs : Bool = true

    # What a DCS string is for.
    private enum DcsKind
      None
      RequestSetting
      UserKeys
      RestoreState
      UserSupplemental
      Capabilities
      Resources
      Sixel
      Tmux
    end

    # The most bytes a DCS string keeps.
    private DCS_LIMIT = 65536

    getter terminal : Terminal
    getter options : Options

    # Replaces the options, such as to let programs read the clipboard from
    # now on. *level* takes effect at the next reset, *file_transfer* only
    # when the emulator is made; the others at once.
    setter options : Options

    @parser = Parser.new
    @output = IO::Memory.new
    @output_handler : Proc(Bytes, Nil)? = nil
    # S8C1T: replies use 8-bit C1 controls.
    @c1 = false
    @level : Int32
    @dcs = DcsKind::None
    @dcs_params = Params.new
    @dcs_data = IO::Memory.new

    # Makes an emulator that writes to *terminal*.
    def initialize(@terminal : Terminal, @options : Options = Options.new)
      @level = @options.level.clamp(1, 5)
      if @options.file_transfer
        @file_transfer = FileTransfer.new do |reply|
          osc_reply(false) { |io| io << "5113;" << reply }
          flush
        end
      end
      @dark = dark?
      @terminal.set_mode(:newline, false)
      @terminal.on(Terminal::Event::Resized) do |ev|
        @tmux.try(&.resize(ev.cols, ev.rows))
        size_report if @modes[Mode::InBandResize]
        flush
      end
    end

    # Returns the file transfers of programs, nil unless
    # `Options#file_transfer` is on.
    getter file_transfer : FileTransfer? = nil

    # Reads *data*, output of the program. Characters and sequences may be split
    # over calls.
    def feed(data : Bytes | String) : Nil
      # The host may have reset the terminal.
      @terminal.set_mode(:newline, false)
      expire_update
      @parser.feed(data.to_slice, self)
      end_placeholder
      flush_tmux
      flush
    end

    # Calls *block* with the bytes to send to the program, as they come; they are
    # only good inside the block. Without one they wait for `#take_output`.
    def on_output(&block : Bytes ->) : Nil
      @output_handler = block
      flush
    end

    # Returns the bytes waiting to be sent to the program and forgets them.
    def take_output : Bytes
      bytes = @output.to_slice.dup
      @output.clear
      bytes
    end

    def output? : Bool
      !@output.empty?
    end

    # Resets the emulator and its terminal as RIS does, or with *hard* false as
    # DECSTR, which keeps the text.
    def reset(hard : Bool = true) : Nil
      hard ? ris : soft_reset
      flush
    end

    # Hands what waits to the handler.
    private def flush : Nil
      return unless (handler = @output_handler) && !@output.empty?
      handler.call(take_output)
    end

    # ---- parser handler

    # :nodoc:
    def print(rune : UInt32) : Nil
      return if vt52_address(rune) || copy_rune(rune) || placeholder_rune(rune)
      @terminal.write(rune.unsafe_chr)
    end

    # :nodoc:
    def print_ascii(bytes : Bytes) : Nil
      end_placeholder
      while @vt52_need > 0 && !bytes.empty?
        vt52_address(bytes[0].to_u32)
        bytes += 1
      end
      @terminal.write_ascii(bytes) unless bytes.empty? || copy_bytes(bytes)
    end

    # :nodoc:
    def execute(byte : UInt8) : Nil
      end_placeholder
      @vt52_need = 0
      return if byte.in?(0x09, 0x0a, 0x0d) && copy_rune(byte.to_u32)
      case byte
      when 0x05 then @output << @options.answerback
      when 0x07 then @terminal.bell
      when 0x08 then @terminal.backspace
      when 0x09 then @terminal.tab
      when 0x0a, 0x0b, 0x0c
        @terminal.index
        @terminal.carriage_return if @modes[Mode::Newline]
      when 0x0d then @terminal.carriage_return
      when 0x0e then @terminal.invoke(1)
      when 0x0f then @terminal.invoke(0)
      end
    end

    # :nodoc:
    def esc_dispatch(inter : UInt32, final : UInt8) : Nil
      end_placeholder
      @modes[Mode::Ansi] ? esc(inter, final) : vt52(final)
    end

    # :nodoc:
    def csi_dispatch(params : Params, prefix : UInt8, inter : UInt32, final : UInt8) : Nil
      end_placeholder
      return if !@modes[Mode::Ansi] || inter == Parser::INVALID
      private_marker = prefix == 0 ? 0_u32 : prefix.to_u32 - 0x3b
      csi(params, (private_marker << 24) | (inter << 8) | final)
    end

    # :nodoc:
    def osc_dispatch(data : Bytes, bell : Bool) : Nil
      end_placeholder
      code, _, arg = String.new(data).partition(';')
      osc(code.to_i? || return, arg, bell)
    end

    # :nodoc:
    def dcs_hook(params : Params, prefix : UInt8, inter : UInt32, final : UInt8) : Nil
      end_placeholder
      @dcs_params = params
      @dcs_data.clear
      @dcs = case {prefix, inter, final.unsafe_chr}
             when {0, '$'.ord, 'q'} then DcsKind::RequestSetting
             when {0, 0, '|'}       then DcsKind::UserKeys
             when {0, '$'.ord, 't'} then DcsKind::RestoreState
             when {0, '!'.ord, 'u'} then DcsKind::UserSupplemental
             when {0, '+'.ord, 'q'} then DcsKind::Capabilities
             when {0, '+'.ord, 'Q'} then DcsKind::Resources
             when {0, 0, 'q'}       then DcsKind::Sixel
             when {0, 0, 'p'}       then params[0] == 1000 ? DcsKind::Tmux : DcsKind::None
             else
               pending_mode(params[0]) if {prefix, inter, final.unsafe_chr} == {'='.ord, 0, 's'}
               DcsKind::None
             end
    end

    # :nodoc:
    def dcs_put(byte : UInt8) : Nil
      return @tmux_data.write_byte(byte) if @dcs.tmux?
      @dcs_data.write_byte(byte) unless @dcs.none? || @dcs_data.size >= (@dcs.sixel? ? GRAPHICS_LIMIT : DCS_LIMIT)
    end

    # :nodoc:
    def dcs_unhook : Nil
      kind = @dcs
      @dcs = DcsKind::None
      return if kind.none?
      if kind.tmux?
        flush_tmux
        return tmux_ended
      end
      if kind.sixel?
        sixel_image(@dcs_params[1], @dcs_data.to_slice)
        @dcs_data.clear
        return
      end
      data = String.new(@dcs_data.to_slice)
      @dcs_data.clear
      case kind
      when .request_setting?   then request_setting(data)
      when .user_keys?         then user_keys(@dcs_params, data)
      when .restore_state?     then restore_state(@dcs_params[0], data)
      when .user_supplemental? then user_supplemental(@dcs_params[0], data)
      when .capabilities?      then request_capabilities(data)
      when .resources?         then request_resources(data)
      end
    end

    # ---- replies, in the 7- or 8-bit C1 controls S7C1T and S8C1T choose

    private def csi_reply(& : IO ->) : Nil
      @c1 ? @output.write_byte(0x9b_u8) : @output << "\e["
      yield @output
    end

    private def dcs_reply(& : IO ->) : Nil
      @c1 ? @output.write_byte(0x90_u8) : @output << "\eP"
      yield @output
      string_end
    end

    # An OSC reply, ended like the request: with BEL or ST.
    private def osc_reply(bell : Bool, & : IO ->) : Nil
      @c1 ? @output.write_byte(0x9d_u8) : @output << "\e]"
      yield @output
      if bell
        @output << '\a'
      else
        string_end
      end
    end

    private def string_end : Nil
      @c1 ? @output.write_byte(0x9c_u8) : @output << "\e\\"
    end
  end
end

require "./emulator/modes"
require "./emulator/designations"
require "./emulator/dispatch"
require "./emulator/controls"
require "./emulator/sgr"
require "./emulator/reports"
require "./emulator/checksum"
require "./emulator/capabilities"
require "./emulator/window"
require "./emulator/device"
require "./emulator/vt52"
require "./emulator/osc"
require "./emulator/notify"
require "./emulator/colors"
require "./emulator/shell"
require "./emulator/contexts"
require "./emulator/serials"
require "./emulator/open_url"
require "./emulator/iterm"
require "./emulator/pointer"
require "./emulator/cursors"
require "./emulator/smooth"
require "./emulator/clipboard"
require "./emulator/input"
require "./emulator/keyboard"
require "./emulator/mouse"
require "./emulator/kitty"
require "./emulator/sixel"
require "./emulator/tmux"
require "./emulator/status"
require "./emulator/activation"
require "./emulator/resume"
require "./emulator/dnd"
require "./emulator/remote_drag"
require "./emulator/glyph"
require "./emulator/capture"
require "./emulator/save"
