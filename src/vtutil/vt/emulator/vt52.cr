class VTUtil::Emulator
  # Bytes of a VT52 ESC Y still to come, and the row it gave.
  @vt52_need = 0
  @vt52_row = 0

  # An ESC sequence in VT52 mode (DECANM reset).
  private def vt52(final : UInt8) : Nil
    t = @terminal
    case final.unsafe_chr
    when 'A' then t.cursor_up
    when 'B' then t.cursor_down
    when 'C' then t.cursor_forward
    when 'D' then t.cursor_back
    when 'F' then vt52_graphics(true)
    when 'G' then vt52_graphics(false)
    when 'H' then t.move_to(0, 0)
    when 'I' then t.reverse_index
    when 'J' then t.erase_display
    when 'K' then t.erase_line
    when 'Y' then @vt52_need = 2
    when 'Z' then @output << "\e/Z"
    when '=' then @modes[Mode::NumericKeypad] = true
    when '>' then @modes[Mode::NumericKeypad] = false
    when '<' then @modes[Mode::Ansi] = true
    end
  end

  # VT52 graphics: the DEC special graphics in G0.
  private def vt52_graphics(on : Bool) : Nil
    @terminal.designate(0, on ? Terminal::Charset::DECSpecial : Terminal::Charset::ASCII)
    @terminal.invoke(0)
  end

  # Takes *rune* as a coordinate of ESC Y; returns false when none is due.
  private def vt52_address(rune : UInt32) : Bool
    return false if @vt52_need == 0
    v = rune.to_i - 32
    if @vt52_need == 2
      @vt52_row = v
      @vt52_need = 1
    else
      @vt52_need = 0
      @terminal.move_to(v, @vt52_row)
    end
    true
  end
end
