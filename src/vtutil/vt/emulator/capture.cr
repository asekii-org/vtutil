require "base64"
require "compress/zlib"

# Captures: the terminal as the escape sequences that recreate it.
class VTUtil::Emulator
  # Returns the screen in use, with the history above it unless *history* is
  # false, as the escape sequences that recreate it when fed to an emulator
  # of a fresh terminal of the same size: rows, styles, hyperlinks, wide and
  # sized text, line sizes, shell integration marks, the cursor, its pen,
  # visibility and shape.
  #
  # With *state*, they recreate all a mirror of the program needs: the titles,
  # the colors the program changed, the main screen and, when in use, the alternate screen above it, the
  # keyboard protocol flags, the modes that differ from their power-on values
  # and the margins.
  #
  # With *images*, they also recreate the images, their placements and
  # animations, as kitty graphics with a private key `K` for what kitty
  # graphics cannot say. An image placed relative to another keeps that only
  # when both were placed by id; otherwise it is placed at its cell.
  #
  # ```
  # copy = VTUtil::Emulator.new(VTUtil::Terminal.new(term.cols, term.rows))
  # copy.feed(emulator.capture(state: true))
  # ```
  def capture(*, history : Bool = true, state : Bool = false, images : Bool = false) : String
    String.build { |io| capture(io, history: history, state: state, images: images) }
  end

  # :ditto:
  def capture(io : IO, *, history : Bool = true, state : Bool = false, images : Bool = false) : Nil
    placements = ->(p : Terminal::Placement) { capture_placement(io, p) } if images
    capture_images(io) if images
    if state
      capture_state(io, history, placements)
    else
      replay(io, history, @terminal.alternate_screen?, placements)
    end
  end

  private def replay(io : IO, history : Bool, alternate : Bool, placements : Proc(Terminal::Placement, Nil)?) : Nil
    @terminal.replay(io, history: history, alternate: alternate, click_events: @click_events, placements: placements)
    capture_relative(io) if placements
  end

  # The modes a capture with state leaves alone: the alternate screen and
  # origin mode have their own sequences, DECCOLM clears the screen, the
  # cursor's visibility comes with its place, and synchronized output would
  # hold back what follows.
  private CAPTURE_SKIPPED = {Terminal::Mode::AltScreen, Terminal::Mode::Origin, Mode::Columns132,
                             Terminal::Mode::CursorVisible, Mode::SynchronizedOutput}

  private def capture_state(io : IO, history : Bool, placements : Proc(Terminal::Placement, Nil)?) : Nil
    t = @terminal
    io << "\e]2;" << t.title.delete(&.control?) << "\e\\" unless t.title.empty?
    io << "\e]1;" << t.icon_title.delete(&.control?) << "\e\\" unless t.icon_title.empty?
    capture_colors(io)
    replay(io, history, false, placements)
    capture_keyboard(io, @kitty_main.last)
    if t.alternate_screen?
      io << "\e[?1049h\e[H"
      replay(io, false, true, placements)
      capture_keyboard(io, @kitty_alt.last)
    end
    io << "\e[>4;" << @modify_other_keys << 'm' unless @modify_other_keys == 0
    MODES.each do |info|
      next if info.fixed || CAPTURE_SKIPPED.includes?(info.target)
      on = capture_mode?(info.target)
      next if on == power_on?(info)
      io << (info.dec ? "\e[?" : "\e[") << info.number << (on ? 'h' : 'l')
    end
    capture_margins(io)
  end

  # Writes the colors the program changed: the palette and the named colors
  # (OSC 21), and the special colors (OSC 5).
  private def capture_colors(io : IO) : Nil
    colors = @terminal.colors
    changed = (0_u32...256_u32).compact_map { |i| colors.changed?(i).try { |rgb| {i.to_s, rgb} } }
    NAMED_COLORS.each { |name, i| colors.changed?(i).try { |rgb| changed << {name, rgb} } }
    dynamic = NAMED_COLORS.select { |_, i| colors.dynamic?(i) }.keys
    unless changed.empty? && dynamic.empty?
      io << "\e]21"
      changed.each { |(key, rgb)| io << ';' << key << '=' << "rgb:%02x/%02x/%02x" % rgb }
      dynamic.each { |key| io << ';' << key << '=' }
      io << "\e\\"
    end
    SPECIAL_COLORS.times do |n|
      rgb = colors.changed?(Palette::SPECIAL_BOLD + n) || next
      io << "\e]5;" << n << ";rgb:%02x/%02x/%02x" % rgb << "\e\\"
    end
  end

  private def capture_keyboard(io : IO, flags : KeyboardFlags) : Nil
    io << "\e[>" << flags.value << 'u' unless flags.none?
  end

  private def capture_mode?(mode : Mode | Terminal::Mode) : Bool
    mode.is_a?(Mode) ? @modes[mode] : @terminal.mode?(mode)
  end

  private def power_on?(info : ModeInfo) : Bool
    mode = info.target
    mode.is_a?(Mode) ? info.on : Terminal::POWER_ON.includes?(mode)
  end

  # Writes the scroll margins, then origin mode with the cursor's place in it.
  private def capture_margins(io : IO) : Nil
    t = @terminal
    top, bottom = t.margins
    left, right = t.side_margins
    vertical = !(top == 0 && bottom == t.rows - 1)
    horizontal = t.mode?(Terminal::Mode::LeftRightMargins) && !(left == 0 && right == t.cols - 1)
    if vertical || horizontal
      io << "\e7"
      io << "\e[" << top + 1 << ';' << bottom + 1 << 'r' if vertical
      io << "\e[" << left + 1 << ';' << right + 1 << 's' if horizontal
      io << "\e8"
    end
    return unless t.mode?(Terminal::Mode::Origin)
    x, y = t.cursor
    io << "\e[?6h\e[" << y - top + 1 << ';' << x - left + 1 << 'H'
  end

  # The placements a capture wrote on the rows of the screen being written.
  @capture_written = [] of Terminal::Placement

  # The base64 characters of one chunk of pixels; a multiple of 4.
  private CAPTURE_CHUNK = 1 << 20

  # Writes the images kept by id, with their frames and animation state, and
  # their virtual placements.
  private def capture_images(io : IO) : Nil
    store = @terminal.image_store
    store.each_image { |id, image, number| capture_image(io, id, image, number) }
    store.each_virtual do |v|
      io << "\e_Ga=p,U=1,q=2,i=" << v.image_id
      io << ",p=" << v.id unless v.id == 0
      io << ",c=" << v.cols << ",r=" << v.rows
      capture_source(io, v.source)
      io << "\e\\"
    end
  end

  private def capture_image(io : IO, id : UInt32, image : Terminal::Image, number : UInt32) : Nil
    keys = "a=t,q=2,i=#{id}"
    keys += ",I=#{number}" unless number == 0
    capture_pixels(io, keys, image, 0) { }
    (1...image.frame_count).each do |n|
      gap = image.gap(n)
      capture_pixels(io, "a=f,q=2,i=#{id},X=1,z=#{gap > 0 ? gap : -1}", image, n) { }
    end
    io << "\e_Ga=a,q=2,i=" << id << ",r=1,z=" << image.gap(0) << "\e\\" if image.gap(0) > 0
    return if image.frame_count == 1 && image.playback.stopped? && image.loops == 0
    state = case image.playback
            in .stopped? then 1
            in .loading? then 2
            in .running? then 3
            end
    io << "\e_Ga=a,q=2,i=" << id << ",c=" << image.current + 1
    io << ",s=" << state << ",v=" << image.loops + 1 << "\e\\"
  end

  # Writes placement *p* at its cell, leaving the cursor where it was; one
  # placed relative to another by id waits for `#capture_relative`.
  private def capture_placement(io : IO, p : Terminal::Placement) : Nil
    return if relative_name(p)
    @capture_written << p
    io << "\e7\e[" << p.col + 1 << 'G'
    if name = @terminal.image_store.name_of?(p)
      io << "\e_Ga=p,q=2,i=" << name[0]
      io << ",p=" << name[1] unless name[1] == 0
      io << ",K=" << capture_flags(p, 0_u32)
      capture_place(io, p)
      io << "\e\\"
    else
      capture_pixels(io, "a=T,q=2,K=#{capture_flags(p, K_ANONYMOUS)}", p.image, 0) do
        capture_place(io, p)
      end
    end
    io << "\e8"
  end

  # Writes the placements relative to others by id on the screen just
  # written, those they hang on first.
  private def capture_relative(io : IO) : Nil
    written = @capture_written
    @capture_written = [] of Terminal::Placement
    relative = @terminal.graphics.placements.select do |p|
      next false unless relative_name(p)
      root = p
      while parent = root.parent
        root = parent
      end
      written.any?(&.same?(root))
    end
    relative.sort_by!(&.depth).each do |p|
      name, parent = relative_name(p).not_nil!
      io << "\e_Ga=p,q=2,i=" << name[0]
      io << ",p=" << name[1] unless name[1] == 0
      io << ",P=" << parent[0] << ",Q=" << parent[1] << ",H=" << p.distance[0] << ",V=" << p.distance[1]
      io << ",K=" << capture_flags(p, 0_u32)
      capture_place(io, p)
      io << "\e\\"
    end
  end

  # The names of *p* and of its parent when both were placed by id.
  private def relative_name(p : Terminal::Placement) : { {UInt32, UInt32}, {UInt32, UInt32} }?
    parent = p.parent || return
    store = @terminal.image_store
    return unless (name = store.name_of?(p)) && (of = store.name_of?(parent))
    {name, of}
  end

  # The bits of `K` for *p*: *flags* with its shape and layer.
  private def capture_flags(p : Terminal::Placement, flags : UInt32) : UInt32
    flags |= K_CONTAIN if p.contain?
    flags | K_LAYER | (p.layer.value.to_u32 << 3)
  end

  # Writes a command with *keys* that sends *pixels*, the size of *image*;
  # the block adds keys to the first chunk.
  # Writes frame *index* of *image*: the palette indices of an indexed image,
  # else its pixels.
  private def capture_pixels(io : IO, keys : String, image : Terminal::Image, index : Int32, &) : Nil
    format, pixels = read_data(image, index)
    packed = IO::Memory.new
    Compress::Zlib::Writer.open(packed, Compress::Deflate::BEST_SPEED) { |z| z.write(pixels) }
    data = Base64.strict_encode(packed.to_slice)
    at = 0
    first = true
    loop do
      chunk = data[at, CAPTURE_CHUNK]
      at += chunk.bytesize
      more = at < data.bytesize
      io << "\e_G"
      if first
        io << keys << ",f=" << format << ",o=z,s=" << image.width << ",v=" << image.height
        yield
        first = false
      else
        io << "q=2"
      end
      io << ",m=1" if more
      io << ';' << chunk << "\e\\"
      break unless more
    end
  end

  private def capture_place(io : IO, p : Terminal::Placement) : Nil
    io << ",c=" << p.cols << ",r=" << p.rows
    capture_source(io, p.source)
    x, y = p.offset
    io << ",X=" << x unless x == 0
    io << ",Y=" << y unless y == 0
    io << ",z=" << p.z unless p.z == 0
    io << ",C=1"
  end

  private def capture_source(io : IO, source : {Int32, Int32, Int32, Int32}) : Nil
    x, y, w, h = source
    io << ",x=" << x << ",y=" << y << ",w=" << w << ",h=" << h
  end
end
