require "base64"

class VTUtil::Emulator
  # The colors OSC 10 to 19 (and the specs after them) set; 15, 16 and 18 are
  # xterm's Tektronix colors, which are skipped.
  private DYNAMIC_COLORS = {10 => Palette::FOREGROUND, 11 => Palette::BACKGROUND, 12 => Palette::CURSOR,
                            13 => Palette::POINTER_FOREGROUND, 14 => Palette::POINTER_BACKGROUND,
                            17 => Palette::SELECTION_BACKGROUND, 19 => Palette::SELECTION_FOREGROUND}

  # The named colors of OSC 21.
  private NAMED_COLORS = {
    "foreground" => Palette::FOREGROUND, "background" => Palette::BACKGROUND,
    "selection_background" => Palette::SELECTION_BACKGROUND,
    "selection_foreground" => Palette::SELECTION_FOREGROUND,
    "cursor" => Palette::CURSOR, "cursor_text" => Palette::REVERSE_CURSOR,
    "visual_bell" => Palette::VISUAL_BELL,
  }

  # The colors OSC 21 `key=` makes dynamic; the others have no such state.
  private DYNAMIC_KEYS = {Palette::CURSOR, Palette::REVERSE_CURSOR, Palette::SELECTION_BACKGROUND,
                          Palette::SELECTION_FOREGROUND, Palette::VISUAL_BELL}

  # The special colors of OSC 5 and 105: bold, underline, blink, reverse
  # and italic.
  private SPECIAL_COLORS = 5

  # OSC 4: sets or reports palette entries, `n;spec` pairs.
  private def osc_palette(arg : String, bell : Bool) : Nil
    each_pair(arg, 256) { |n, spec| color_spec(n.to_u32, "4;#{n}", spec, bell) }
  end

  # OSC 5: sets or reports the special colors, `c;spec` pairs.
  private def osc_special(arg : String, bell : Bool) : Nil
    each_pair(arg, SPECIAL_COLORS) { |n, spec| color_spec(Palette::SPECIAL_BOLD + n, "5;#{n}", spec, bell) }
  end

  # Yields the `n;spec` pairs of *arg* with *n* below *count*.
  private def each_pair(arg : String, count : Int32, & : Int32, String ->) : Nil
    arg.split(';').each_slice(2) do |pair|
      next unless pair.size == 2 && (n = pair[0].to_i?) && 0 <= n < count
      yield n, pair[1]
    end
  end

  # OSC 10 to 19: the default, cursor, pointer and selection colors, each spec
  # after the first for the next number.
  private def osc_dynamic(code : Int32, arg : String, bell : Bool) : Nil
    arg.split(';').each_with_index(code) do |spec, n|
      DYNAMIC_COLORS[n]?.try { |index| color_spec(index, n.to_s, spec, bell) }
    end
  end

  # Sets color *index* to *spec*, or answers `?` after *label*.
  private def color_spec(index : UInt32, label : String, spec : String, bell : Bool) : Nil
    if spec == "?"
      r, g, b = @terminal.colors[index].map { |v| (v.to_i * 257).to_s(16, precision: 4) }
      osc_reply(bell) { |io| io << label << ";rgb:" << r << '/' << g << '/' << b }
    elsif rgb = Palette.parse(spec)
      @terminal.colors[index] = rgb
    end
  end

  # OSC 21 (kitty color control): `key=spec` sets (an `@alpha` after the
  # spec is dropped), `key=?` asks, `key=` makes the color dynamic and `key`
  # resets it; keys are the names above or palette numbers. One reply
  # answers every question, a color without a value of its own (dynamic) as
  # `key=`, unknown keys as `unknown=base64(key)` without padding.
  private def osc_color_control(arg : String, bell : Bool) : Nil
    colors = @terminal.colors
    replies = [] of {String, String}
    arg.delete { |c| !c.ascii? || !c.printable? }.split(';') do |record|
      key, equals, value = record.partition('=')
      next if key.empty?
      index = NAMED_COLORS[key]? || key.to_u32?.try { |n| n if n < 256 }
      if index.nil?
        replies << {"unknown", Base64.strict_encode(key).rstrip('=')}
      elsif value == "?"
        replies << {key, color_value(index)}
      elsif equals.empty?
        colors[index] = nil
      elsif value.empty?
        colors.dynamic(index) if DYNAMIC_KEYS.includes?(index)
      elsif rgb = Palette.parse(value.partition('@')[0])
        colors[index] = rgb
      end
    end
    return if replies.empty?
    osc_reply(bell) do |io|
      io << "21"
      replies.each { |(key, value)| io << ';' << key << '=' << value }
    end
  end

  # The value OSC 21 answers for color *index*: empty for one without a
  # value of its own.
  private def color_value(index : UInt32) : String
    colors = @terminal.colors
    return "" if colors.dynamic?(index)
    if index.in?(Palette::SELECTION_BACKGROUND, Palette::SELECTION_FOREGROUND, Palette::VISUAL_BELL)
      return "" unless colors.changed?(index)
    end
    "rgb:%02x/%02x/%02x" % colors[index]
  end

  # OSC 104 and 105 (no indices: all), and 110 to 119 for the colors of 10 to 19.
  private def osc_reset_colors(code : Int32, arg : String) : Nil
    case code
    when 104 then reset_range(arg, 0_u32, 256)
    when 105 then reset_range(arg, Palette::SPECIAL_BOLD, SPECIAL_COLORS)
    else          @terminal.colors[DYNAMIC_COLORS[code - 100]] = nil
    end
  end

  # Takes the theme's back for the colors *arg* numbers from *first* on, all
  # *count* without any.
  private def reset_range(arg : String, first : UInt32, count : Int32) : Nil
    if arg.empty?
      count.times { |n| @terminal.colors[first + n] = nil }
    else
      arg.split(';') { |n| n.to_i?.try { |i| @terminal.colors[first + i] = nil if 0 <= i < count } }
    end
  end

  # XTPUSHCOLORS (`CSI Ps # P`), OSC 30001: saves the program's colors in
  # slot *Ps* (1-10), or above the top one.
  private def xtpushcolors(p : Params) : Nil
    colors = @terminal.colors
    p.given?(0) ? colors.push(p[0]) : colors.push
  end

  # XTPOPCOLORS (`CSI Ps # Q`), OSC 30101: restores the colors of slot *Ps*,
  # or of the top one, and drops it.
  private def xtpopcolors(p : Params) : Nil
    colors = @terminal.colors
    p.given?(0) ? colors.pop(p[0]) : colors.pop
  end

  # XTREPORTCOLORS (`CSI # R`): reports the top slot and how many are used.
  private def xtreportcolors(p : Params) : Nil
    colors = @terminal.colors
    csi_reply { |io| io << '?' << colors.saved_top << ';' << colors.saved_count << "#Q" }
  end
end
