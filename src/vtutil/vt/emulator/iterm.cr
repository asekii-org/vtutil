require "base64"

require "./iterm_file"

class VTUtil::Emulator
  # The most text OSC 1337 CopyToClipboard keeps.
  private COPY_LIMIT = 64 * 1024 * 1024

  private ATTENTION = {"yes" => Terminal::Attention::Yes, "no" => Terminal::Attention::No,
                       "once" => Terminal::Attention::Once, "fireworks" => Terminal::Attention::Fireworks}

  # The text printed between OSC 1337 CopyToClipboard and EndCopy, nil
  # outside; *general* is false for the clipboards that drop it (find, font,
  # rule).
  @iterm_copy : {Bool, IO::Memory}? = nil

  # OSC 1337 (iTerm2): `Capabilities`, `ReportCellSize`, `ClearScrollback`,
  # `EndCopy`, `SetMark`, `StealFocus`, inline files (`File=`,
  # `MultipartFile=`, `FilePart=`, `FileEnd`) and `key=value` records
  # separated by `;`.
  private def osc_iterm(arg : String, bell : Bool) : Nil
    case arg
    when "Capabilities"
      return osc_reply(bell) { |io| io << "1337;Capabilities=" << features }
    when "ReportCellSize"
      width, height = @terminal.cell_pixels
      return osc_reply(bell) { |io| io << "1337;ReportCellSize=" << height.to_f << ';' << width.to_f << ";1.0" }
    when "ClearScrollback" then return @terminal.clear_history
    when "EndCopy"         then return end_copy
    when "SetMark"         then return @terminal.set_mark
    when "StealFocus"      then return @terminal.window_action(:focus)
    when "FileEnd"         then return iterm_file_end
    when .starts_with?("File=")
      return iterm_file(arg[5..])
    when .starts_with?("MultipartFile=")
      return iterm_multipart(arg[14..])
    when .starts_with?("FilePart=")
      return iterm_part(arg[9..])
    when .starts_with?("CopyToClipboard")
      return start_copy(arg.partition('=')[2])
    when .starts_with?("SetBadgeFormat=")
      return badge_format(arg[15..])
    when .starts_with?("ReportVariable=")
      return report_variable(arg[15..], bell)
    end
    arg.split(';').each do |record|
      key, _, value = record.partition('=')
      case key
      when "SetUserVar"       then user_var(value)
      when "CurrentDir"       then local_directory(value)
      when "CursorShape"      then iterm_cursor(value)
      when "RequestAttention" then ATTENTION[value]?.try { |how| @terminal.request_attention(how) }
      end
    end
  end

  # `SetUserVar=name=base64`; no `=value` unsets.
  private def user_var(value : String) : Nil
    name, eq, data = value.partition('=')
    return if name.empty?
    if eq.empty?
      @terminal.set_user_var(name, nil)
    else
      decoded = decode64(data) || return
      @terminal.set_user_var(name, String.new(decoded).scrub)
    end
  end

  # `CursorShape=0` block, `1` bar, `2` underline; blinking stays as it was.
  private def iterm_cursor(value : String) : Nil
    shape = {"0" => 0, "1" => 2, "2" => 1}[value]? || return
    blinking = @terminal.cursor_style.default? || @terminal.cursor_style.value.odd?
    @terminal.cursor_style = Terminal::CursorStyle.new(shape * 2 + (blinking ? 1 : 2))
  end

  private def badge_format(data : String) : Nil
    decoded = decode64(data) || return
    @terminal.badge = String.new(decoded).scrub.delete(&.control?)
  end

  # `ReportVariable=base64 name`: answers `Terminal#variable`; unknown
  # ones are empty.
  private def report_variable(data : String, bell : Bool) : Nil
    name = String.new(decode64(data) || return).scrub
    value = @terminal.variable(name)
    osc_reply(bell) { |io| io << "1337;ReportVariable=" << Base64.strict_encode(value || "") }
  end

  # `CopyToClipboard=name`: what follows up to `EndCopy` is not shown; it goes
  # to the clipboard (*name* empty or `general`), the other named clipboards
  # drop it.
  private def start_copy(name : String) : Nil
    @iterm_copy = {name.empty? || name == "general", IO::Memory.new}
  end

  private def end_copy : Nil
    return unless copy = @iterm_copy
    @iterm_copy = nil
    general, io = copy
    @terminal.copy(String.new(io.to_slice).scrub) if general
  end

  # Takes *rune*, printed or a tab, CR or LF, for a copy in progress; returns
  # whether there was one.
  private def copy_rune(rune : UInt32) : Bool
    return false unless copy = @iterm_copy
    io = copy[1]
    io << rune.unsafe_chr if io.bytesize < COPY_LIMIT
    true
  end

  # Takes *bytes* for a copy in progress; returns whether there was one.
  private def copy_bytes(bytes : Bytes) : Bool
    return false unless copy = @iterm_copy
    io = copy[1]
    io.write(bytes[0, Math.min(bytes.size, COPY_LIMIT - io.bytesize)]) if io.bytesize < COPY_LIMIT
    true
  end

  private def reset_iterm : Nil
    @iterm_file = nil
    @iterm_copy = nil
  end
end
