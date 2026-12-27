class VTUtil::Emulator
  private SMOOTH_MAX         =              4
  private SMOOTH_LIMIT       = 2147483647_i64
  private SMOOTH_KEYS        = "aixywhokpdPe"
  private SMOOTH_ACTION_KEYS = {"d" => "xywhokpP", "s" => "dP", "r" => "", "q" => ""}

  # OSC 2254: `a=d` defines, `a=s` scrolls, `a=r` removes and `a=q` asks
  # about smooth scroll regions; keys are `key=value` separated by `:`.
  private def osc_smooth(arg : String, bell : Bool) : Nil
    return unless keys = smooth_parse(arg)
    case keys["a"]
    when "d" then smooth_define(keys)
    when "s" then smooth_move(keys)
    when "r" then smooth_remove(keys)
    when "q" then smooth_query(keys, bell)
    end
  end

  private def smooth_parse(arg : String) : Hash(String, String)?
    keys = {} of String => String
    arg.split(':', remove_empty: true).each do |kv|
      return nil unless kv.size >= 3 && kv[1] == '='
      key, value = kv[0].to_s, kv[2..]
      return nil unless SMOOTH_KEYS.includes?(key) && !keys.has_key?(key)
      return nil unless smooth_valid?(key, value)
      keys[key] = value
    end
    keys.has_key?("a") ? keys : nil
  end

  private def smooth_valid?(key : String, value : String) : Bool
    case key
    when "a"      then value.in?("d", "s", "r", "q")
    when "o"      then value.in?("v", "h")
    when "p"      then value.in?("0", "1")
    when "e"      then value.size == 1 && value[0].ascii_letter?
    when "P", "d" then !!value.to_i64?.try { |n| n.abs <= SMOOTH_LIMIT }
    when "k"      then !!value.to_i?.try(&.> 0)
    else               !!value.to_i?.try(&.>= 0)
    end
  end

  private def smooth_int(keys : Hash(String, String), key : String, default : Int32) : Int32
    keys[key]?.try(&.to_i) || default
  end

  private def smooth_define(keys : Hash(String, String)) : Nil
    id = smooth_int(keys, "i", 0)
    t = @terminal
    x = smooth_int(keys, "x", 1) - 1
    y = smooth_int(keys, "y", 1) - 1
    return unless 0 <= x < t.cols && 0 <= y < t.rows
    w = smooth_int(keys, "w", 0)
    h = smooth_int(keys, "h", 0)
    w = t.cols - x if w == 0
    h = t.rows - y if h == 0
    return if x + w > t.cols || y + h > t.rows
    vertical = keys["o"]? != "h"
    size = vertical ? t.cell_pixels[1] : t.cell_pixels[0]
    return unless size > 0
    start = keys["P"]?.try(&.to_i64) || 0_i64
    return unless start % size == 0
    return if !t.smooth_region?(id) && t.smooth_regions.size >= SMOOTH_MAX
    capacity = smooth_int(keys, "k", 1).clamp(1, vertical ? h : w)
    scrollback = vertical && keys["p"]? != "1" && x == 0 && y == 0 && w == t.cols &&
                 !t.alternate_screen? && t.history_limit > 0
    begin
      region = t.smooth_region(x, y, width: w, height: h, vertical: vertical,
        capacity: capacity, scrollback: scrollback, id: id)
    rescue ArgumentError
      return
    end
    region.scroll_to(start) unless start == 0
  end

  private def smooth_move(keys : Hash(String, String)) : Nil
    return unless region = @terminal.smooth_region?(smooth_int(keys, "i", 0))
    if target = keys["P"]?
      region.scroll_to(target.to_i64.clamp(-SMOOTH_LIMIT, SMOOTH_LIMIT))
    elsif delta = keys["d"]?
      region.scroll_to((region.position + delta.to_i64).clamp(-SMOOTH_LIMIT, SMOOTH_LIMIT))
    end
  end

  private def smooth_remove(keys : Hash(String, String)) : Nil
    if id = keys["i"]?.try(&.to_i)
      @terminal.smooth_region?(id).try(&.remove)
    else
      @terminal.smooth_regions.each(&.remove)
    end
  end

  private def smooth_query(keys : Hash(String, String), bell : Bool) : Nil
    if action = keys["e"]?
      osc_reply(bell) do |io|
        io << "2254;a=q"
        next unless known = SMOOTH_ACTION_KEYS[action]?
        io << ":e=" << action
        known.each_char do |k|
          key = k.to_s
          next unless value = keys[key]?
          next if smooth_default?(action, key, value)
          io << ':' << key << '=' << value
        end
      end
    elsif (id = smooth_int(keys, "i", 0)) > 0
      osc_reply(bell) do |io|
        io << "2254;a=q:i=" << id
        next unless region = @terminal.smooth_region?(id)
        position = region.position
        io << ":P=" << position << ":r=" << region.offset << ":b=" << region.kept_before << ":f=" << region.kept_after
      end
    else
      osc_reply(bell) { |io| io << "2254;a=q:n=" << SMOOTH_MAX }
    end
  end

  private def smooth_default?(action : String, key : String, value : String) : Bool
    case key
    when "x", "y", "k"      then value == "1"
    when "w", "h", "p", "d" then value == "0"
    when "o"                then value == "v"
    when "P"                then action != "s" && value == "0"
    else                         false
    end
  end
end
