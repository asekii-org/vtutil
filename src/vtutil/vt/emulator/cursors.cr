class VTUtil::Emulator
  # kitty's shapes for `CSI > Ps SP q` and the styles they give.
  private EXTRA_SHAPES = {
     1 => Terminal::CursorStyle::SteadyBlock,
     2 => Terminal::CursorStyle::SteadyBar,
     3 => Terminal::CursorStyle::SteadyUnderline,
    29 => Terminal::CursorStyle::Default,
  }

  # How the extra cursors' colors were last set, as reported back.
  @extra_text_spec = "0"
  @extra_cursor_spec = "0"

  # `CSI > Ps ; … SP q`: sets, removes or reports extra cursors (kitty's
  # multiple cursors).
  private def multi_cursor(p : Params) : Nil
    return csi_reply { |io| io << ">1;2;3;29;30;40;100;101 q" } if p.empty?
    shape = p.raw(0) || 0
    case shape
    when 100 then return report_extra_cursors
    when 101
      return csi_reply { |io| io << ">101;30:" << @extra_text_spec << ";40:" << @extra_cursor_spec << " q" }
    when 30, 40 then return extra_cursor_colors(shape, p)
    end
    style = EXTRA_SHAPES[shape]?
    return unless shape == 0 || style
    p.each_group do |i, n|
      next if i == 0
      args = Array(Int32).new(n) { |k| p.raw(i + k + 1) || 0 }
      case p.raw(i)
      when 0 then extra_at(style, *@terminal.cursor)
      when 2 then args.each_slice(2) { |yx| extra_at(style, yx[1] - 1, yx[0] - 1) if yx.size == 2 }
      when 4 then extra_rects(style, args)
      end
    end
  end

  # Adds an extra cursor in *style* at *x*, *y*, or removes it for nil.
  private def extra_at(style : Terminal::CursorStyle?, x : Int32, y : Int32) : Nil
    return unless 0 <= x < @terminal.cols && 0 <= y < @terminal.rows
    style ? @terminal.add_cursor(x, y, style) : @terminal.remove_cursor(x, y)
  end

  # Rectangles `top:left:bottom:right` (1-based); fewer than four numbers
  # mean the whole screen.
  private def extra_rects(style : Terminal::CursorStyle?, args : Array(Int32)) : Nil
    cols, rows = @terminal.cols, @terminal.rows
    if args.size < 4
      return @terminal.clear_cursors unless style
      return rows.times { |y| cols.times { |x| @terminal.add_cursor(x, y, style) } }
    end
    args.each_slice(4) do |r|
      next unless r.size == 4
      (Math.max(r[0] - 1, 0)..Math.min(r[2] - 1, rows - 1)).each do |y|
        (Math.max(r[1] - 1, 0)..Math.min(r[3] - 1, cols - 1)).each { |x| extra_at(style, x, y) }
      end
    end
  end

  # `>100;shape:2:y:x;… SP q`.
  private def report_extra_cursors : Nil
    csi_reply do |io|
      io << ">100"
      @terminal.extra_cursors.each do |(x, y, style)|
        io << ';' << (EXTRA_SHAPES.key_for?(style) || 29) << ":2:" << y + 1 << ':' << x + 1
      end
      io << " q"
    end
  end

  # `CSI > 30|40 ; spec SP q`: spec `0` unset, `1` special, `2:r:g:b` or
  # `5:index`.
  private def extra_cursor_colors(which : Int32, p : Params) : Nil
    p.each_group do |i, n|
      next if i == 0
      args = Array(Int32).new(n) { |k| p.raw(i + k + 1) || 0 }
      kind = p.raw(i) || 0
      color, spec = case kind
                    when 2
                      next unless args.size >= 3
                      r, g, b = args[0].clamp(0, 255), args[1].clamp(0, 255), args[2].clamp(0, 255)
                      {Color.rgb(r, g, b), "2:#{args[0, 3].join(':')}"}
                    when 5
                      next unless args.size >= 1 && 0 <= args[0] < 256
                      {args[0], "5:#{args[0]}"}
                    when 0, 1 then {nil, kind.to_s}
                    else           next
                    end
      if which == 30
        @terminal.extra_cursor_text_color = color
        @extra_text_spec = spec
      else
        @terminal.extra_cursor_color = color
        @extra_cursor_spec = spec
      end
    end
  end

  private def reset_extra_cursors : Nil
    @terminal.clear_cursors
    @terminal.extra_cursor_color = nil
    @terminal.extra_cursor_text_color = nil
    @extra_text_spec = @extra_cursor_spec = "0"
  end
end
