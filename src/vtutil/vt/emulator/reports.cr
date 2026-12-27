class VTUtil::Emulator
  # The firmware version DA2 reports.
  private FIRMWARE = 10

  # ---- device attributes

  private def da1(p : Params) : Nil
    return unless p[0] == 0
    csi_reply { |io| io << (@level == 1 ? "?1;2c" : "?#{60 + @level};1;4;6;9;15;17;21;22;28c") }
  end

  private def da2(p : Params) : Nil
    csi_reply { |io| io << ">61;" << FIRMWARE << ";0c" } if p[0] == 0
  end

  private def da3(p : Params) : Nil
    dcs_reply { |io| io << "!|00000000" } if p[0] == 0
  end

  # ---- status reports

  private def dsr(p : Params) : Nil
    case p[0]
    when 5 then csi_reply { |io| io << "0n" }
    when 6
      row, col = report_position
      csi_reply { |io| io << row << ';' << col << 'R' }
    end
  end

  # The DEC status requests that always get the same answer: no printer, no
  # user-defined keys locked, a North American keyboard, no locator, no macros,
  # no data errors and no sessions.
  private FIXED_STATUS = {15 => "?13n", 25 => "?20n", 26 => "?27;1;0;0n", 53 => "?50n", 55 => "?50n",
                          56 => "?57;0n", 62 => "0*{", 75 => "?70n", 85 => "?83n"}

  private def decdsr(p : Params) : Nil
    case p[0]
    when 6
      row, col = report_position
      csi_reply { |io| io << '?' << row << ';' << col << ';' << @terminal.page + 1 << 'R' }
    when  63 then dcs_reply { |io| io << p[1] << "!~0000" }
    when 996 then color_scheme_report
    when 998 then visibility_report
    else          FIXED_STATUS[p[0]]?.try { |answer| csi_reply { |io| io << answer } }
    end
  end

  # The cursor's row and column from 1, relative to the margins in origin mode.
  private def report_position : {Int32, Int32}
    x, y = @terminal.cursor
    left, top = origin
    {y - top + 1, x - left + 1}
  end

  # The column and row positions count from: the margins' in origin mode.
  private def origin : {Int32, Int32}
    @terminal.mode?(:origin) ? {@terminal.side_margins[0], @terminal.margins[0]} : {0, 0}
  end

  # ---- unsolicited reports (modes 2031, 2033, 2048)

  @visible = true
  # Whether the background was dark at the last look.
  @dark : Bool

  # Tells the emulator whether its window can be seen; programs that set
  # mode 2033 hear when it changes.
  def visible=(visible : Bool) : Bool
    unless visible == @visible
      @visible = visible
      visibility_report if @modes[Mode::VisibilityReports]
      flush
    end
    visible
  end

  # Returns whether the background is dark, the color scheme programs are told.
  def dark? : Bool
    r, g, b = @terminal.colors.background
    r.to_i * 299 + g.to_i * 587 + b.to_i * 114 < 128_000
  end

  # Tells programs that set mode 2031 the color scheme when it went from dark to
  # light or back; call it after the theme changed.
  def color_scheme_changed : Nil
    dark = dark?
    return if dark == @dark
    @dark = dark
    color_scheme_report if @modes[Mode::ColorSchemeReports]
    flush
  end

  private def color_scheme_report : Nil
    @dark = dark?
    csi_reply { |io| io << "?997;" << (@dark ? 1 : 2) << 'n' }
  end

  private def visibility_report : Nil
    csi_reply { |io| io << "?999;" << (@visible ? 1 : 2) << 'n' }
  end

  # `CSI 48 ; rows ; cols ; height ; width t`, sizes in cells and pixels.
  private def size_report : Nil
    width, height = @terminal.cell_pixels
    cols, rows = @terminal.cols, @terminal.rows
    csi_reply { |io| io << "48;" << rows << ';' << cols << ';' << rows * height << ';' << cols * width << 't' }
  end

  # ---- DECRQSS

  private def request_setting(data : String) : Nil
    t = @terminal
    text = case data
           when "m"   then String.build { |io| sgr_params(io, t.pen.style); io << 'm' }
           when "r"   then "#{t.margins[0] + 1};#{t.margins[1] + 1}r"
           when "s"   then "#{t.side_margins[0] + 1};#{t.side_margins[1] + 1}s"
           when "\"p" then "#{60 + @level};#{@c1 ? 0 : 1}\"p"
           when "\"q" then "#{t.protected? ? 1 : 0}\"q"
           when " q"  then "#{t.cursor_style.value} q"
           when " p"  then "#{@scroll_speed} p"
           when "t"   then "#{Math.max(t.rows, 24)}t"
           when "$|"  then "#{t.cols}$|"
           when "*|"  then "#{t.rows}*|"
           when "$}"  then "#{t.on_status_line? ? 1 : 0}$}"
           when "$~"  then "#{t.status_line.value}$~"
           when "*x"  then "#{t.stream_attributes? ? 1 : 2}*x"
           end
    dcs_reply { |io| text ? (io << "1$r" << text) : (io << "0$r") }
  end

  # ---- presentation state (DECRQPSR, DECRSPS)

  private def decrqpsr(p : Params) : Nil
    case p[0]
    when 1 then dcs_reply { |io| io << "1$u"; cursor_information(io) }
    when 2 then dcs_reply { |io| io << "2$u"; @terminal.tab_stops.join(io, '/') { |stop, o| o << stop + 1 } }
    end
  end

  # DECCIR: position, page, rendition, protection, flags and character sets.
  private def cursor_information(io : IO) : Nil
    x, y = @terminal.cursor
    pen = @terminal.pen
    charsets = @terminal.charsets
    rendition = bits(pen.bold?, !pen.underline.none?, pen.blink?, pen.reverse?)
    flags = bits(@terminal.mode?(:origin), charsets.single == 2, charsets.single == 3, @terminal.wrap_pending?)
    size96 = bits(charsets[0].set96?, charsets[1].set96?, charsets[2].set96?, charsets[3].set96?)
    io << y + 1 << ';' << x + 1 << ';' << @terminal.page + 1 << ';'
    io << rendition << ';' << (@terminal.protected? ? 'A' : '@') << ';' << flags << ';'
    io << charsets.gl << ';' << charsets.gr << ';' << size96 << ';'
    4.times { |g| io << DESIGNATION[charsets[g]] }
  end

  # The character DEC writes four flags as, the first in the lowest bit.
  private def bits(*flags : Bool) : Char
    value = 0x40
    flags.each_with_index { |on, i| value |= 1 << i if on }
    value.unsafe_chr
  end

  private def restore_state(kind : Int32, data : String) : Nil
    case kind
    when 1 then restore_cursor_information(data)
    when 2 then @terminal.tab_stops = data.split('/').compact_map(&.to_i?.try(&.-(1)))
    end
  end

  private def restore_cursor_information(data : String) : Nil
    parts = data.split(';', 10)
    return if parts.size < 10
    row, col, page = {0, 1, 2}.map { |i| parts[i].to_i? || 1 }
    rendition, protection, flags, size96 = {3, 4, 5, 8}.map { |i| parts[i][0]?.try(&.ord) || 0x40 }
    t = @terminal
    t.go_to_page(page - 1)
    t.pen = t.pen.with(bold: rendition.bit(0) == 1,
      underline: rendition.bit(1) == 1 ? UnderlineStyle::Single : UnderlineStyle::None,
      blink: rendition.bit(2) == 1, reverse: rendition.bit(3) == 1)
    t.protected = protection.bit(0) == 1
    t.set_mode(:origin, flags.bit(0) == 1)
    charsets = Terminal::CharsetState.new
    charsets.gl = (parts[6].to_i? || 0).clamp(0, 3)
    charsets.gr = (parts[7].to_i? || 2).clamp(0, 3)
    charsets.single = flags.bit(1) == 1 ? 2 : flags.bit(2) == 1 ? 3 : -1
    restore_designations(charsets, parts[9], size96)
    left, top = origin
    t.move_to(col - 1 - left, row - 1 - top)
    t.wrap_pending = flags.bit(3) == 1
  end

  # Takes the character sets of *designations*, one after another, those of 96
  # characters by the bits of *size96*.
  private def restore_designations(charsets : Terminal::CharsetState, designations : String, size96 : Int32) : Nil
    chars = designations.each_char
    4.times do |g|
      char = chars.next
      break unless char.is_a?(Char)
      key = char.ord
      if char.in?('%', '"')
        final = chars.next
        break unless final.is_a?(Char)
        key = (key << 8) | final.ord
      end
      table = size96.bit(g) == 1 ? DESIGNATE_96 : DESIGNATE_94
      charsets[g] = table[key]? || Terminal::Charset::ASCII
    end
    @terminal.charsets = charsets
  end

  # ---- terminal state (DECRQTSR): the color table only

  private def decrqtsr(p : Params) : Nil
    case p[0]
    when 1 then dcs_reply { |io| io << "1$s" }
    when 2 then dcs_reply { |io| io << "2$s"; color_table(io, p[1] == 1) }
    end
  end

  # The first 16 colors as `n;2;red;green;blue` in percent, or with *hls*
  # `n;1;hue;lightness;saturation`.
  private def color_table(io : IO, hls : Bool) : Nil
    16.times do |i|
      rgb = @terminal.colors[i]
      parts = hls ? hls_of(rgb) : rgb.map { |value| percent(value) }
      io << '/' if i > 0
      io << i << (hls ? ";1;" : ";2;") << parts[0] << ';' << parts[1] << ';' << parts[2]
    end
  end

  private def percent(v : UInt8) : Int32
    (v.to_i * 100 + 127) // 255
  end

  # Hue (0-360, blue at 0 as DEC counts), lightness and saturation (0-100).
  private def hls_of(rgb : Palette::RGB) : {Int32, Int32, Int32}
    r, g, b = rgb.map(&./(255.0))
    max = Math.max(r, Math.max(g, b))
    min = Math.min(r, Math.min(g, b))
    l = (max + min) / 2
    return {0, (l * 100).round.to_i, 0} if max == min
    d = max - min
    s = l > 0.5 ? d / (2 - max - min) : d / (max + min)
    h = if max == r
          (g - b) / d + (g < b ? 6 : 0)
        elsif max == g
          (b - r) / d + 2
        else
          (r - g) / d + 4
        end
    {((h * 60).round.to_i + 120) % 360, (l * 100).round.to_i, (s * 100).round.to_i}
  end

  # ---- other reports

  private def decrqde(p : Params) : Nil
    csi_reply { |io| io << @terminal.rows << ';' << @terminal.cols << ";1;1;" << @terminal.page + 1 << "\"w" }
  end

  private def decrqupss(p : Params) : Nil
    dcs_reply { |io| io << (@upss.set96? ? 1 : 0) << "!u" << DESIGNATION[@upss] }
  end

  # DECAUPSS: the set SCS designates with `<`.
  private def user_supplemental(kind : Int32, data : String) : Nil
    return if data.empty?
    key = data.size == 2 ? (data[0].ord << 8) | data[1].ord : data[0].ord
    set = kind == 1 ? DESIGNATE_96[key]? : DESIGNATE_94[key]?
    @upss = set if set
  end
end
