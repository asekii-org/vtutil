class VTUtil::Emulator
  # Older X cursor names OSC 22 also takes.
  private POINTER_ALIASES = {
    "left_ptr" => PointerShape::Default, "xterm" => PointerShape::Text, "ibeam" => PointerShape::Text,
    "pointing_hand" => PointerShape::Pointer, "hand2" => PointerShape::Pointer, "hand" => PointerShape::Pointer,
    "question_arrow" => PointerShape::Help, "whats_this" => PointerShape::Help,
    "clock" => PointerShape::Wait, "watch" => PointerShape::Wait,
    "half-busy" => PointerShape::Progress, "left_ptr_watch" => PointerShape::Progress,
    "tcross" => PointerShape::Crosshair, "plus" => PointerShape::Cell, "cross" => PointerShape::Cell,
    "fleur" => PointerShape::Move, "pointer-move" => PointerShape::Move,
    "right_side" => PointerShape::EResize, "top_right_corner" => PointerShape::NeResize,
    "top_left_corner" => PointerShape::NwResize, "top_side" => PointerShape::NResize,
    "bottom_right_corner" => PointerShape::SeResize, "bottom_left_corner" => PointerShape::SwResize,
    "bottom_side" => PointerShape::SResize, "left_side" => PointerShape::WResize,
    "sb_h_double_arrow" => PointerShape::EwResize, "sb_v_double_arrow" => PointerShape::NsResize,
    "dnd-link" => PointerShape::Alias, "dnd-copy" => PointerShape::Copy, "dnd-none" => PointerShape::Grab,
    "crossed_circle" => PointerShape::NotAllowed, "forbidden" => PointerShape::NotAllowed,
    "zoom-in" => PointerShape::ZoomIn, "zoom-out" => PointerShape::ZoomOut,
  }

  private def pointer_named(name : String) : PointerShape?
    PointerShape.parse_css?(name) || POINTER_ALIASES[name]?
  end

  # OSC 22: `[=]names` replaces the top shape, `>names` pushes each, `<`
  # pops one, `?names` asks which are known (`1`/`0` each, or the shape of
  # `__current__`, `__default__`, `__grabbed__`).
  private def osc_pointer(arg : String, bell : Bool) : Nil
    op = arg[0]?
    op = '=' unless op && op.in?('=', '>', '<', '?')
    names = op == arg[0]? ? arg[1..] : arg
    case op
    when '<'
      @terminal.pop_pointer_shape
    when '?'
      osc_reply(bell) do |io|
        io << "22;"
        names.split(',').join(io, ',') { |name, each_io| each_io << pointer_answer(name) }
      end
    when '='
      @terminal.pointer_shape = names.split(',').compact_map { |name| pointer_named(name) }.last?
    else
      names.split(',').each do |name|
        pointer_named(name).try { |shape| @terminal.push_pointer_shape(shape) }
      end
    end
  end

  private def pointer_answer(name : String) : String
    case name
    when "__current__" then @terminal.pointer_shape.try(&.css) || "0"
    when "__default__" then PointerShape::Text.css
    when "__grabbed__" then PointerShape::Default.css
    else                    pointer_named(name) ? "1" : "0"
    end
  end
end
