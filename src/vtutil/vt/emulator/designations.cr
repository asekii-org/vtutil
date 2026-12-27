class VTUtil::Emulator
  # The final (and the `%` or `"` before it, as the high byte) of each
  # 94-character set's designation (SCS, DECRSPS, DECAUPSS).
  private DESIGNATE_94 = {
    'B'.ord                  => Terminal::Charset::ASCII,
    '0'.ord                  => Terminal::Charset::DECSpecial,
    '<'.ord                  => Terminal::Charset::DECSupplemental,
    ('%'.ord << 8) | '5'.ord => Terminal::Charset::DECSupplemental,
    '>'.ord                  => Terminal::Charset::DECTechnical,
    'A'.ord                  => Terminal::Charset::UK,
    '4'.ord                  => Terminal::Charset::Dutch,
    'C'.ord                  => Terminal::Charset::Finnish,
    '5'.ord                  => Terminal::Charset::Finnish,
    'R'.ord                  => Terminal::Charset::French,
    'f'.ord                  => Terminal::Charset::French,
    'Q'.ord                  => Terminal::Charset::FrenchCanadian,
    '9'.ord                  => Terminal::Charset::FrenchCanadian,
    'K'.ord                  => Terminal::Charset::German,
    'Y'.ord                  => Terminal::Charset::Italian,
    'E'.ord                  => Terminal::Charset::NorwegianDanish,
    '6'.ord                  => Terminal::Charset::NorwegianDanish,
    '`'.ord                  => Terminal::Charset::NorwegianDanish,
    ('%'.ord << 8) | '6'.ord => Terminal::Charset::Portuguese,
    'Z'.ord                  => Terminal::Charset::Spanish,
    'H'.ord                  => Terminal::Charset::Swedish,
    '7'.ord                  => Terminal::Charset::Swedish,
    '='.ord                  => Terminal::Charset::Swiss,
  }

  # The final of each 96-character set's designation.
  private DESIGNATE_96 = {'A'.ord => Terminal::Charset::Latin1}

  # The designation reported for each set (DECCIR, DECRQUPSS).
  private DESIGNATION = {
    Terminal::Charset::ASCII => "B", Terminal::Charset::DECSpecial => "0",
    Terminal::Charset::DECSupplemental => "%5", Terminal::Charset::DECTechnical => ">",
    Terminal::Charset::UK => "A", Terminal::Charset::Dutch => "4", Terminal::Charset::Finnish => "C",
    Terminal::Charset::French => "R", Terminal::Charset::FrenchCanadian => "Q",
    Terminal::Charset::German => "K", Terminal::Charset::Italian => "Y",
    Terminal::Charset::NorwegianDanish => "E", Terminal::Charset::Portuguese => "%6",
    Terminal::Charset::Spanish => "Z", Terminal::Charset::Swedish => "H", Terminal::Charset::Swiss => "=",
    Terminal::Charset::Latin1 => "A",
  }
end
