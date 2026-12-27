class VTUtil::Emulator
  # How DECRQCRA sums (XTCHECKSUM); xterm's bits.
  @[Flags]
  private enum ChecksumExt
    # Report the sum, not its negation.
    Positive
    # Leave out the video attributes.
    NoAttributes
    # Count blank cells, as is always done here.
    NoTrim
    # Count cells never written, as is always done here.
    Drawn
    # Count whole code points and combining marks, not their low 8 bits.
    Wide
  end

  # What each attribute adds to a checksum.
  private CHECKSUM_ATTRS = { {Attr::Protected, 0x04}, {Attr::Reverse, 0x10}, {Attr::Underline, 0x20},
                            {Attr::Blink, 0x40}, {Attr::Bold, 0x80} }

  @checksum_ext = ChecksumExt::None

  private def xtchecksum(p : Params) : Nil
    @checksum_ext = ChecksumExt.new(p[0] & 0x1f)
  end

  # DECRQCRA: the checksum of a rectangle.
  private def decrqcra(p : Params) : Nil
    ext = @checksum_ext
    sum = 0
    each_cell(p, 2, p[1, 1] - 1) do |cell|
      next if cell.attr.wdummy?
      sum += checksum_text(cell, ext.wide?)
      CHECKSUM_ATTRS.each { |flag, value| sum += value if cell.attr.includes?(flag) } unless ext.no_attributes?
    end
    sum = -sum unless ext.positive?
    dcs_reply { |io| io << p[0] << "!~"; (sum & 0xffff).to_s(io, 16, upcase: true, precision: 4) }
  end

  # The text part of *cell*'s checksum: the low 8 bits of its first code
  # point, or with *wide* every code point of its cluster.
  private def checksum_text(cell : Cell, wide : Bool) : Int32
    return 0x20 if cell.rune == 0
    return (cell.rune & 0xff).to_i unless wide
    cell.cluster.try { |text| text.each_char.sum(&.ord) } || cell.rune.to_i
  end

  # XTREPORTSGR: the SGR attributes every cell of the rectangle shares, as
  # `CSI Ps m`.
  private def xtreportsgr(p : Params) : Nil
    shared = nil
    each_cell(p, 0, nil) { |cell| shared = shared ? common(shared, style_of(cell)) : style_of(cell) }
    return unless style = shared
    csi_reply { |io| sgr_params(io, style); io << 'm' }
  end

  private def style_of(cell : Cell) : Terminal::Style
    Terminal::Style.new(cell.fg, cell.bg, cell.ul_color, cell.attr & Attr::SGR_RESET, cell.overline)
  end

  # What *a* and *b* share, the rest as by default.
  private def common(a : Terminal::Style, b : Terminal::Style) : Terminal::Style
    underline = a.attr.underline_style == b.attr.underline_style ? a.attr.underline_style : UnderlineStyle::None
    Terminal::Style.new(a.fg == b.fg ? a.fg : Palette::FOREGROUND, a.bg == b.bg ? a.bg : Palette::BACKGROUND,
      a.ul == b.ul ? a.ul : Palette::UNSET, (a.attr & b.attr).with_underline(underline), a.overline && b.overline)
  end

  # Yields the cells of the rectangle of parameters *i* to *i* + 3 on page *page*.
  private def each_cell(p : Params, i : Int32, page : Int32?, & : Cell ->) : Nil
    if @terminal.mode?(:origin)
      top, bottom = @terminal.margins
      left, right = @terminal.side_margins
    else
      top, bottom = 0, @terminal.rows - 1
      left, right = 0, @terminal.cols - 1
    end
    area = rect(p, i)
    y0, y1 = {area.y, area.y + area.height - 1}.map { |y| (y + top).clamp(top, bottom) }
    x0, x1 = {area.x, area.x + area.width - 1}.map { |x| (x + left).clamp(left, right) }
    (y0..y1).each { |y| (x0..x1).each { |x| yield @terminal.cell(x, y, page: page) } }
  end

  private def reset_reports : Nil
    @checksum_ext = ChecksumExt::None
  end
end
