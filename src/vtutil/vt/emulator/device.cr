class VTUtil::Emulator
  private alias Volume = Terminal::BellVolume

  # The volume of each DECSWBV and DECSMBV parameter, 0 to 8.
  private WARNING_VOLUMES = {Volume::Off, Volume::Off, Volume::Low, Volume::Low, Volume::Low,
                             Volume::High, Volume::High, Volume::High, Volume::High}
  private MARGIN_VOLUMES = {Volume::High, Volume::Off, Volume::Low, Volume::Low, Volume::Low,
                            Volume::High, Volume::High, Volume::High, Volume::High}

  # DECLL: 0 puts every LED out, 1-3 light one, 21-23 put one out.
  private def decll(p : Params) : Nil
    return @terminal.leds = Terminal::Leds::None if p.empty?
    leds = @terminal.leds
    p.each do |n|
      case n
      when 0      then leds = Terminal::Leds::None
      when 1..3   then leds |= Terminal::Leds.new(1_u8 << (n - 1))
      when 21..23 then leds &= ~Terminal::Leds.new(1_u8 << (n - 21))
      end
    end
    @terminal.leds = leds
  end

  private def decswbv(p : Params) : Nil
    WARNING_VOLUMES[p[0]]?.try { |v| @terminal.bell_volume = v }
  end

  private def decsmbv(p : Params) : Nil
    MARGIN_VOLUMES[p[0]]?.try { |v| @terminal.margin_bell_volume = v }
  end
end
