require "base64"
require "compress/zlib"
require "./diacritics"

# :nodoc:
lib LibShm
  fun shm_open(name : UInt8*, oflag : Int32, mode : UInt32) : Int32
  fun shm_unlink(name : UInt8*) : Int32
end

class VTUtil::Emulator
  # :nodoc:
  # The keys of a kitty graphics command (`ESC _ G keys ; payload ESC \`).
  struct GraphicsCommand
    private FIRST = 'A'.ord
    private LAST  = 'z'.ord

    private enum Kind : UInt8
      None
      Letter
      Unsigned
      Signed
    end

    private KINDS = begin
      t = StaticArray(Kind, 58).new(Kind::None)
      "atode".each_char { |k| t[k.ord - FIRST] = Kind::Letter }
      "qfsvSOiIpmNxywhXYcrCUPQK".each_char { |k| t[k.ord - FIRST] = Kind::Unsigned }
      "zHV".each_char { |k| t[k.ord - FIRST] = Kind::Signed }
      t
    end

    private DEFAULTS = {'a' => 't'.ord, 't' => 'd'.ord, 'f' => 32, 'd' => 'a'.ord}

    @values = StaticArray(Int64, 58).new(0_i64)
    @given = 0_u64

    def initialize
      DEFAULTS.each { |k, v| @values[k.ord - FIRST] = v.to_i64 }
    end

    # Reads `key=value,…`; returns false when malformed.
    def parse(data : Bytes) : Bool
      i = 0
      n = data.size
      while i < n
        if data[i] == ','.ord
          i += 1
          next
        end
        k = data[i].to_i32
        return false unless FIRST <= k <= LAST && (kind = KINDS[k - FIRST]) != Kind::None
        return false unless i + 1 < n && data[i + 1] == '='.ord
        j = data.index(','.ord.to_u8, i + 2) || n
        return false unless v = value(kind, data[i + 2, j - i - 2])
        @values[k - FIRST] = v
        @given |= 1_u64 << (k - FIRST)
        i = j
      end
      true
    end

    def has?(key : Char) : Bool
      @given.bit(key.ord - FIRST) == 1
    end

    def char(key : Char) : Char
      @values[key.ord - FIRST].to_i32.unsafe_chr
    end

    def uint(key : Char) : UInt32
      @values[key.ord - FIRST].to_u32!
    end

    def int(key : Char) : Int32
      @values[key.ord - FIRST].to_i32!
    end

    private def value(kind : Kind, s : Bytes) : Int64?
      return nil if s.empty?
      return s.size == 1 ? s[0].to_i64 : nil if kind.letter?
      neg = kind.signed? && s[0] == '-'.ord
      s += 1 if neg
      return nil if s.empty?
      v = 0_i64
      s.each do |b|
        return nil unless '0'.ord <= b <= '9'.ord
        v = v * 10 + (b - '0'.ord)
        return nil if v > UInt32::MAX
      end
      neg ? -v : v
    end
  end

  # :nodoc:
  # A kitty graphics command that failed: its error code and message.
  class GraphicsError < Exception
    getter code : String

    def initialize(@code : String, message : String)
      super(message)
    end
  end

  # An image the terminal keeps, with its id.
  private record KittyImage, id : UInt32, image : Terminal::Image

  # A placeholder cell being read: its row, column and id marks.
  private record PendingPlaceholder, marks : Array(Int32)

  # The last placeholder cell written, with the cursor after it.
  private record LastPlaceholder, id : UInt32, placement : UInt32, row : Int32, col : Int32, high : Int32,
    cursor : {Int32, Int32}

  # Bits of the private key `K`, which captures use to say what kitty
  # graphics cannot: `K_CONTAIN` places an image keeping its shape (as
  # iTerm2 images are), `K_ANONYMOUS` places one sent with `a=T` without
  # keeping it by id (as sixel images are), `K_LAYER` takes the
  # `Terminal::ImageLayer` from the next two bits instead of from `z`.
  private K_CONTAIN   = 1_u32
  private K_ANONYMOUS = 2_u32
  private K_LAYER     = 4_u32

  # The most bytes an image may hold.
  private GRAPHICS_LIMIT = 320 * 1024 * 1024
  # The ids given to images sent without one start here.
  private FIRST_IMAGE_ID = 0x7fff_0000_u32
  # The z below which images go under the background of cells.
  private BELOW_BACKGROUND = -1_073_741_824
  # The milliseconds a new frame shows when the program gives none.
  private DEFAULT_GAP = 40

  private FEATURE_KEYS = {
    't' => "tofsvSO", 'T' => "tofsvSOpxywhXYcrCUzPQHV", 'q' => "tofsvSO",
    'f' => "tofsvSOxycrzXY", 'p' => "pxywhXYcrCUzPQHV", 'd' => "dpxyz",
    'a' => "svrcz", 'c' => "rcxywhXYC", 'r' => "r",
  }

  # The most encoded bytes in a chunk of a reply to the read action.
  private READ_CHUNK = 4096

  private FEATURE_ONES = {'C', 'U', 'X'}

  # The first chunk of a transmission while more come, and the payload so far.
  @kitty_pending : GraphicsCommand? = nil
  @kitty_data = IO::Memory.new
  @next_image_id = FIRST_IMAGE_ID
  @placeholder : PendingPlaceholder? = nil
  @read_token : Bytes? = nil
  @last_placeholder : LastPlaceholder? = nil

  # Returns the image a program sent with id *id* (kitty graphics), nil when
  # there is none.
  def kitty_image(id : Int) : Terminal::Image?
    @terminal.image_store[id.to_u32]?
  end

  # Gives the program a new token to read the data of the images it shows
  # with (kitty graphics `a=r`), replacing the last; give one only to
  # programs you trust, such as a pager of the scrollback.
  def give_read_token : Nil
    token = Random::Secure.random_bytes(24)
    @read_token = token
    @output << "\e_Ga=r;" << Base64.strict_encode(token) << "\e\\"
  end

  # :nodoc:
  def apc_dispatch(data : Bytes) : Nil
    end_placeholder
    return glyph_dispatch(data) if data.size >= 5 && data[0, 5] == "25a1;".to_slice
    return if data.empty? || data[0] != 'G'.ord
    semi = data.index(';'.ord.to_u8)
    keys = semi ? data[1, semi - 1] : data[1..]
    payload = semi ? data[(semi + 1)..] : Bytes.empty
    cmd = GraphicsCommand.new
    return graphics_reply(cmd, "EINVAL:malformed command") unless cmd.parse(keys)
    if pending = @kitty_pending
      @kitty_data.write(payload)
      return if cmd.uint('m') == 1
      cmd = pending
      payload = @kitty_data.to_slice.dup
      @kitty_pending = nil
      @kitty_data.clear
    elsif cmd.uint('m') == 1 && cmd.char('a').in?('t', 'T', 'q', 'f')
      @kitty_pending = cmd
      @kitty_data.clear
      @kitty_data.write(payload)
      return
    end
    graphics_command(cmd, payload)
  rescue e : GraphicsError
    graphics_reply(cmd || GraphicsCommand.new, "#{e.code}:#{e.message}")
  end

  private def graphics_command(cmd : GraphicsCommand, payload : Bytes) : Nil
    case cmd.char('a')
    when 'q'
      cmd.has?('e') ? feature_reply(cmd) : transmit(cmd, payload)
    when 't', 'T' then transmit(cmd, payload)
    when 'p'      then put_image(cmd)
    when 'd'      then delete_images(cmd)
    when 'f'      then load_frame(cmd, payload)
    when 'a'      then control_animation(cmd)
    when 'c'      then compose_frames(cmd)
    when 'r'      then read_image(cmd, payload)
    else               raise GraphicsError.new("EINVAL", "unknown action #{cmd.char('a')}")
    end
  end

  private def transmit(cmd : GraphicsCommand, payload : Bytes) : Nil
    data = load_image_data(cmd, payload)
    data = inflate(data) if cmd.has?('o')
    made = indexed_image(cmd, data) || begin
      w, h, pixels = decode_pixels(cmd, data)
      Terminal::Image.new(w, h, pixels)
    end
    return graphics_reply(cmd, "OK") if cmd.char('a') == 'q'
    if cmd.char('a') == 'T' && cmd.uint('K') & K_ANONYMOUS != 0
      return put(cmd, KittyImage.new(0, made))
    end
    id = cmd.has?('i') ? cmd.uint('i') : new_image_id
    @terminal.image_store.store(id, made, cmd.uint('I'))
    image = KittyImage.new(id, made)
    if cmd.char('a') == 'T'
      put(cmd, image)
    else
      graphics_reply(cmd, "OK", image)
    end
  end

  private def new_image_id : UInt32
    while @terminal.image_store.includes?(@next_image_id)
      @next_image_id = @next_image_id == UInt32::MAX ? FIRST_IMAGE_ID : @next_image_id + 1
    end
    @next_image_id
  end

  # The bytes of the image from the medium `t` names.
  private def load_image_data(cmd : GraphicsCommand, payload : Bytes) : Bytes
    raw = begin
      Base64.decode(String.new(payload))
    rescue Base64::Error
      raise GraphicsError.new("EINVAL", "bad base64 data")
    end
    case cmd.char('t')
    when 'd' then raw
    when 'f', 't'
      path = String.new(raw)
      data = read_file(path, cmd)
      if cmd.char('t') == 't' && path.includes?("tty-graphics-protocol")
        File.delete?(path) rescue nil
      end
      data
    when 's' then read_shm(String.new(raw), cmd)
    else          raise GraphicsError.new("EINVAL", "unknown medium")
    end
  end

  private def read_file(path : String, cmd : GraphicsCommand) : Bytes
    File.open(path) do |f|
      f.seek(cmd.uint('O').to_i64) if cmd.has?('O')
      size = cmd.has?('S') ? cmd.uint('S').to_i64 : f.size - f.pos
      raise GraphicsError.new("EINVAL", "image file too large") if size > GRAPHICS_LIMIT
      buf = Bytes.new(size.to_i)
      f.read_fully(buf)
      buf
    end
  rescue e : File::Error | IO::EOFError
    raise GraphicsError.new("EBADF", e.message || "cannot read #{path}")
  end

  private def read_shm(name : String, cmd : GraphicsCommand) : Bytes
    fd = LibShm.shm_open(name, LibC::O_RDONLY, 0_u32)
    raise GraphicsError.new("EBADF", "cannot open shared memory #{name}") if fd < 0
    io = IO::FileDescriptor.new(fd)
    begin
      io.seek(cmd.uint('O').to_i64) if cmd.has?('O')
      size = cmd.has?('S') ? cmd.uint('S').to_i64 : io.info.size - io.pos
      raise GraphicsError.new("EINVAL", "image too large") if size > GRAPHICS_LIMIT
      buf = Bytes.new(size.to_i)
      io.read_fully(buf)
      buf
    rescue e : IO::Error
      raise GraphicsError.new("EBADF", e.message || "cannot read shared memory")
    ensure
      io.close
      LibShm.shm_unlink(name)
    end
  end

  private def inflate(data : Bytes) : Bytes
    Compress::Zlib::Reader.open(IO::Memory.new(data)) do |z|
      buf = IO::Memory.new
      IO.copy(z, buf, GRAPHICS_LIMIT)
      buf.to_slice
    end
  rescue Compress::Zlib::Error | Compress::Deflate::Error
    raise GraphicsError.new("EINVAL", "bad zlib data")
  end

  # The image of palette indices *data* holds in format `f` 8 or 16, nil in
  # other formats.
  private def indexed_image(cmd : GraphicsCommand, data : Bytes) : Terminal::Image?
    f = cmd.uint('f')
    return unless f.in?(8, 16)
    w = cmd.uint('s').to_i64
    h = cmd.uint('v').to_i64
    raise GraphicsError.new("EINVAL", "no size given") unless w > 0 && h > 0
    raise GraphicsError.new("EINVAL", "image too large") if w * h * 4 > GRAPHICS_LIMIT
    raise GraphicsError.new("ENODATA", "too little data") if data.size < w * h * (f // 8)
    Terminal::Image.indexed(w.to_i, h.to_i, data, alpha: f == 16)
  end

  # Width, height and RGBA pixels of *data* in format `f`.
  private def decode_pixels(cmd : GraphicsCommand, data : Bytes) : {Int32, Int32, Bytes}
    case f = cmd.uint('f')
    when 100
      png = Terminal::Image.decode?(data) || raise GraphicsError.new("EBADPNG", "not a PNG image")
      {png.width, png.height, png.pixels}
    when 24, 32
      w = cmd.uint('s').to_i64
      h = cmd.uint('v').to_i64
      raise GraphicsError.new("EINVAL", "no size given") unless w > 0 && h > 0
      raise GraphicsError.new("EINVAL", "image too large") if w * h * 4 > GRAPHICS_LIMIT
      n = (w * h).to_i
      bpp = f == 24 ? 3 : 4
      raise GraphicsError.new("ENODATA", "too little data") if data.size < n * bpp
      return {w.to_i, h.to_i, data[0, n * 4].dup} if bpp == 4
      rgba = Bytes.new(n * 4)
      n.times do |i|
        rgba[i * 4] = data[i * 3]
        rgba[i * 4 + 1] = data[i * 3 + 1]
        rgba[i * 4 + 2] = data[i * 3 + 2]
        rgba[i * 4 + 3] = 255_u8
      end
      {w.to_i, h.to_i, rgba}
    else
      raise GraphicsError.new("EINVAL", "unknown format #{f}")
    end
  end

  # The image a command names by id `i` or number `I`.
  private def named_image(cmd : GraphicsCommand) : KittyImage?
    store = @terminal.image_store
    id = if cmd.has?('i')
           cmd.uint('i')
         elsif cmd.has?('I')
           store.id_for_number?(cmd.uint('I'))
         end
    return unless id && (image = store[id]?)
    KittyImage.new(id, image)
  end

  private def put_image(cmd : GraphicsCommand) : Nil
    image = named_image(cmd) || raise GraphicsError.new("ENOENT", "no such image")
    put(cmd, image)
  end

  private def put(cmd : GraphicsCommand, image : KittyImage) : Nil
    img = image.image
    x = cmd.uint('x').to_i64.clamp(0_i64, img.width.to_i64).to_i
    y = cmd.uint('y').to_i64.clamp(0_i64, img.height.to_i64).to_i
    w = cmd.uint('w').to_i64
    h = cmd.uint('h').to_i64
    w = (img.width - x).to_i64 if w <= 0 || x + w > img.width
    h = (img.height - y).to_i64 if h <= 0 || y + h > img.height
    raise GraphicsError.new("EINVAL", "the source rectangle is empty") if w <= 0 || h <= 0
    source = {x, y, w.to_i, h.to_i}
    pid = cmd.uint('p')
    cols = cmd.uint('c').to_i
    rows = cmd.uint('r').to_i
    if cmd.uint('U') == 1
      place_virtual(image, pid, cols, rows, source)
      return graphics_reply(cmd, "OK", image)
    end
    parent = relative_parent(cmd)
    z = cmd.int('z')
    layer = if cmd.uint('K') & K_LAYER != 0
              Terminal::ImageLayer.from_value?(((cmd.uint('K') >> 3) & 3).to_u8) || Terminal::ImageLayer::AboveText
            elsif z < BELOW_BACKGROUND
              Terminal::ImageLayer::BelowBackground
            else
              z < 0 ? Terminal::ImageLayer::BelowText : Terminal::ImageLayer::AboveText
            end
    begin
      cursor = cmd.uint('C') == 1 || parent ? Terminal::ImageCursor::Stay : Terminal::ImageCursor::After
      options = {cols: cols > 0 ? cols : nil, rows: rows > 0 ? rows : nil,
                 at: parent ? {cmd.int('H'), cmd.int('V')} : nil, relative_to: parent,
                 source: source, offset: {cmd.uint('X').to_i, cmd.uint('Y').to_i}, layer: layer, z: z,
                 contain: cmd.uint('K') & K_CONTAIN != 0, cursor: cursor}
      if image.id == 0
        @terminal.place_image(img, **options)
      else
        @terminal.image_store.place(image.id, pid, **options)
      end
    rescue e : ArgumentError | IndexError
      raise GraphicsError.new("EINVAL", e.message || "cannot place the image")
    end
    graphics_reply(cmd, "OK", image)
  end

  # The placement a command places relative to (`P`, `Q`).
  private def relative_parent(cmd : GraphicsCommand) : Terminal::Placement?
    return unless cmd.has?('P')
    @terminal.image_store.placement?(cmd.uint('P'), cmd.uint('Q')) || raise GraphicsError.new("ENOPARENT", "the parent placement doesn't exist")
  end

  private def place_virtual(image : KittyImage, pid : UInt32, cols : Int32, rows : Int32,
                            source : {Int32, Int32, Int32, Int32}) : Nil
    cw, ch = @terminal.cell_pixels
    w, h = source[2], source[3]
    if cols <= 0 && rows <= 0
      cols = (w + cw - 1) // cw
      rows = (h + ch - 1) // ch
    elsif cols <= 0
      cols = ((rows * ch * w) / (h * cw).to_f).ceil.to_i
    elsif rows <= 0
      rows = ((cols * cw * h) / (w * ch).to_f).ceil.to_i
    end
    @terminal.image_store.place_virtual(image.id, pid, Math.max(cols, 1), Math.max(rows, 1), source)
  end

  private def delete_images(cmd : GraphicsCommand) : Nil
    what = cmd.char('d')
    free = what.uppercase?
    touched = [] of UInt32
    case what.downcase
    when 'a'
      remove_shown(touched) { true }
    when 'i'
      id = cmd.uint('i')
      pid = cmd.has?('p') ? cmd.uint('p') : nil
      remove_kitty(touched) { |img, p| img == id && (pid.nil? || p == pid) }
    when 'n'
      if id = @terminal.image_store.id_for_number?(cmd.uint('I'))
        pid = cmd.has?('p') ? cmd.uint('p') : nil
        remove_kitty(touched) { |img, p| img == id && (pid.nil? || p == pid) }
      end
    when 'c'
      cx, cy = @terminal.cursor
      remove_shown(touched) { |p| covers?(p, cx, cy) }
    when 'p'
      x, y = cmd.int('x') - 1, cmd.int('y') - 1
      remove_shown(touched) { |p| covers?(p, x, y) }
    when 'q'
      x, y, z = cmd.int('x') - 1, cmd.int('y') - 1, cmd.int('z')
      remove_shown(touched) { |p| p.z == z && covers?(p, x, y) }
    when 'x'
      x = cmd.int('x') - 1
      remove_shown(touched) { |p| covers?(p, x, nil) }
    when 'y'
      y = cmd.int('y') - 1
      remove_shown(touched) { |p| covers?(p, nil, y) }
    when 'z'
      z = cmd.int('z')
      remove_shown(touched) { |p| p.z == z }
    when 'r'
      lo, hi = cmd.uint('x'), cmd.uint('y')
      remove_kitty(touched) { |img, _| lo <= img <= hi }
    when 'f'
      return delete_frame(cmd, free)
    end
    touched.uniq.each { |id| @terminal.image_store.release(id) } if free
  end

  private def covers?(p : Terminal::Placement, col : Int32?, row : Int32?) : Bool
    x, y = p.cell
    (col.nil? || x <= col < x + p.cols) && (row.nil? || y <= row < y + p.rows)
  end

  # Removes the placements of the shown screen the block selects.
  private def remove_shown(touched : Array(UInt32), & : Terminal::Placement -> Bool) : Nil
    @terminal.remove_images do |p|
      next false unless yield p
      @terminal.image_store.name_of?(p).try { |name| touched << name[0] }
      true
    end
  end

  # Removes the placements, on every screen, and the virtual placements the
  # block selects by image and placement id.
  private def remove_kitty(touched : Array(UInt32), & : UInt32, UInt32 -> Bool) : Nil
    touched.concat(@terminal.image_store.remove { |id, pid| yield id, pid })
  end

  # Answers a command that named an image (`i` or `I`), unless `q` keeps
  # it quiet.
  private def graphics_reply(cmd : GraphicsCommand, message : String, image : KittyImage? = nil,
                             frame : Int32? = nil) : Nil
    return unless cmd.has?('i') || cmd.has?('I')
    quiet = cmd.uint('q')
    return if quiet >= 2 || (quiet == 1 && message == "OK")
    @output << "\e_G"
    id = image.try(&.id) || cmd.uint('i')
    @output << "i=" << id if cmd.has?('i') || image
    @output << (cmd.has?('i') || image ? "," : "") << "I=" << cmd.uint('I') if cmd.has?('I')
    @output << ",p=" << cmd.uint('p') if cmd.has?('p')
    @output << ",r=" << frame if frame
    @output << ';' << message << "\e\\"
  end

  private def feature_reply(cmd : GraphicsCommand) : Nil
    return unless cmd.has?('i')
    return if cmd.uint('q') >= 1
    action = cmd.char('e')
    @output << "\e_Gi=" << cmd.uint('i')
    if keys = FEATURE_KEYS[action]?
      @output << ",e=" << action
      keys.each_char do |k|
        next unless cmd.has?(k)
        case k
        when 't', 'o', 'd'
          @output << ',' << k << '=' << cmd.char(k)
        when 'f'
          f = cmd.uint('f')
          @output << ",f=" << f if f.in?(8, 16, 24, 32, 100)
        when 'z', 'H', 'V'
          @output << ',' << k << '=' << cmd.int(k) if cmd.int(k) != 0
        when 's'
          s = cmd.uint('s')
          @output << ",s=" << s if s != 0 && (action != 'a' || s <= 3)
        else
          v = cmd.uint(k)
          next if v == 0 || (FEATURE_ONES.includes?(k) && v != 1)
          @output << ',' << k << '=' << v
        end
      end
    end
    @output << ";OK\e\\"
  end

  # ---- animation

  private def animated_image(cmd : GraphicsCommand) : KittyImage
    unless cmd.has?('i') || cmd.has?('I')
      raise GraphicsError.new("EINVAL", "no image id or number")
    end
    kitty = named_image(cmd) || raise GraphicsError.new("ENOENT", "no such image")
    raise GraphicsError.new("EINVAL", "indexed images have no animation") if kitty.image.indexes
    kitty
  end

  # Replies to the read action with the data of a frame, in chunks.
  private def read_image(cmd : GraphicsCommand, payload : Bytes) : Nil
    given = Base64.decode(String.new(payload)) rescue Bytes.empty
    token = @read_token
    raise GraphicsError.new("EPERM", "no read token") unless token && token == given
    kitty = named_image(cmd) || raise GraphicsError.new("ENOENT", "no such image")
    image = kitty.image
    frame = cmd.has?('r') && cmd.uint('r') > 0 ? cmd.uint('r').to_i64 : image.current.to_i64 + 1
    raise GraphicsError.new("ENOENT", "no frame #{frame}") unless frame <= image.frame_count
    format, data = read_data(image, frame.to_i32 - 1)
    encoded = Base64.strict_encode(data)
    at = 0
    loop do
      chunk = encoded[at, READ_CHUNK]
      at += chunk.bytesize
      @output << "\e_Gi=" << kitty.id
      @output << ",I=" << cmd.uint('I') if cmd.has?('I') && !cmd.has?('i')
      if at == chunk.bytesize
        @output << ",r=" << frame << ",f=" << format << ",s=" << image.width << ",v=" << image.height
      end
      @output << ",m=" << (at < encoded.bytesize ? 1 : 0) << ';' << chunk << "\e\\"
      break unless at < encoded.bytesize
    end
  end

  # The format and data of frame *index* of *image* as the read action sends
  # them.
  private def read_data(image : Terminal::Image, index : Int32) : {Int32, Bytes}
    return {32, image.frame(index)} unless index == 0 && (pairs = image.indexes)
    return {16, pairs} if image.indexed_alpha?
    {8, Bytes.new(pairs.size // 2) { |i| pairs[i * 2] }}
  end

  private def load_frame(cmd : GraphicsCommand, payload : Bytes) : Nil
    kitty = animated_image(cmd)
    image = kitty.image
    data = load_image_data(cmd, payload)
    data = inflate(data) if cmd.has?('o')
    w, h, pixels = decode_pixels(cmd, data)
    if w > image.width || h > image.height
      raise GraphicsError.new("EINVAL", "frame of #{w}x#{h} larger than the image of #{image.width}x#{image.height}")
    end
    count = image.frame_count
    r = cmd.uint('r').to_i64
    z = cmd.int('z')
    replace = cmd.uint('X') == 1
    x = cmd.uint('x').to_i32!
    y = cmd.uint('y').to_i32!
    begin
      if 1 <= r <= count
        index = r.to_i32 - 1
        image.draw(pixels, x, y, w, h, index: index, replace: replace)
        image.set_gap(index, Math.max(z, 0)) if z != 0
      else
        c = cmd.uint('c').to_i64
        gap = z > 0 ? z : z < 0 ? 0 : DEFAULT_GAP
        index = if c > 0
                  raise GraphicsError.new("ENOENT", "no frame #{c}") if c > count
                  image.add_frame(base: c.to_i32 - 1, gap: gap)
                elsif (color = cmd.uint('Y')) != 0
                  image.add_frame(canvas(image.width, image.height, color), gap)
                else
                  image.add_frame(gap: gap)
                end
        image.draw(pixels, x, y, w, h, index: index, replace: replace)
      end
    rescue e : ArgumentError
      raise GraphicsError.new("EINVAL", e.message || "cannot add the frame")
    end
    graphics_reply(cmd, "OK", kitty, index + 1)
  end

  private def control_animation(cmd : GraphicsCommand) : Nil
    kitty = animated_image(cmd)
    image = kitty.image
    count = image.frame_count
    r = cmd.uint('r').to_i64
    z = cmd.int('z')
    image.set_gap(r.to_i32 - 1, Math.max(z, 0)) if 1 <= r <= count && z != 0
    c = cmd.uint('c').to_i64
    image.show(c.to_i32 - 1) if 1 <= c <= count && c - 1 != image.current
    image.loops = cmd.uint('v').to_i32! - 1 if cmd.uint('v') > 0
    case cmd.uint('s')
    when 1 then image.stop
    when 2 then image.play(image.loops, loading: true)
    when 3 then image.play(image.loops)
    else
      image.play(image.loops, loading: image.playback.loading?) if cmd.uint('v') > 0 && !image.playback.stopped?
    end
  end

  private def compose_frames(cmd : GraphicsCommand) : Nil
    kitty = animated_image(cmd)
    image = kitty.image
    count = image.frame_count
    r = cmd.uint('r').to_i64
    c = cmd.uint('c').to_i64
    raise GraphicsError.new("ENOENT", "no source frame #{r}") unless 1 <= r <= count
    raise GraphicsError.new("ENOENT", "no destination frame #{c}") unless 1 <= c <= count
    w = cmd.has?('w') && cmd.uint('w') > 0 ? cmd.uint('w').to_i64 : image.width.to_i64
    h = cmd.has?('h') && cmd.uint('h') > 0 ? cmd.uint('h').to_i64 : image.height.to_i64
    dx, dy = cmd.uint('x').to_i64, cmd.uint('y').to_i64
    sx, sy = cmd.uint('X').to_i64, cmd.uint('Y').to_i64
    if dx + w > image.width || dy + h > image.height
      raise GraphicsError.new("EINVAL", "the destination rectangle is out of bounds")
    end
    if sx + w > image.width || sy + h > image.height
      raise GraphicsError.new("EINVAL", "the source rectangle is out of bounds")
    end
    if r == c && Math.max(sx, dx) < Math.min(sx, dx) + w && Math.max(sy, dy) < Math.min(sy, dy) + h
      raise GraphicsError.new("EINVAL", "the rectangles overlap in the same frame")
    end
    image.copy(r.to_i32 - 1, c.to_i32 - 1, from_x: sx.to_i32, from_y: sy.to_i32, x: dx.to_i32, y: dy.to_i32,
      width: w.to_i32, height: h.to_i32, replace: cmd.uint('C') == 1)
    graphics_reply(cmd, "OK", kitty)
  end

  private def delete_frame(cmd : GraphicsCommand, free : Bool) : Nil
    return unless cmd.has?('i') || cmd.has?('I')
    return unless kitty = named_image(cmd)
    count = kitty.image.frame_count
    if count == 1
      @terminal.image_store.delete(kitty.id) if free
      return
    end
    kitty.image.delete_frame((cmd.uint('r').to_i64.clamp(1_i64, count.to_i64) - 1).to_i32)
  end

  # A frame filled with *color*, `0xRRGGBBAA`.
  private def canvas(width : Int32, height : Int32, color : UInt32) : Bytes
    pixels = Bytes.new(width * height * 4)
    px = StaticArray[(color >> 24).to_u8!, (color >> 16).to_u8!, (color >> 8).to_u8!, color.to_u8!]
    (width * height).times { |i| px.to_slice.copy_to(pixels + i * 4) }
    pixels
  end

  # ---- unicode placeholders: cells showing parts of virtual placements

  # Reads a printed character that may belong to a placeholder cell; returns
  # whether it did.
  private def placeholder_rune(rune : UInt32) : Bool
    if (pending = @placeholder) && (index = DIACRITIC_INDEX[rune]?)
      pending.marks << index if pending.marks.size < 3
      return true
    end
    end_placeholder
    return false unless rune == PLACEHOLDER
    @placeholder = PendingPlaceholder.new([] of Int32)
    true
  end

  # Writes the placeholder cell being read, if any.
  private def end_placeholder : Nil
    return unless pending = @placeholder
    @placeholder = nil
    marks = pending.marks
    pen = @terminal.pen
    unless id = placeholder_color(pen.fg)
      @last_placeholder = nil
      return @terminal.write(' ')
    end
    pid = pen.underline_color.try { |c| placeholder_color(c) } || 0_u32
    row = marks[0]?
    col = marks[1]?
    high = marks[2]?
    last = @last_placeholder
    if last && last.cursor == @terminal.cursor && last.id == id && last.placement == pid &&
       (row.nil? || row == last.row) && col.nil?
      row = last.row
      col = last.col + 1
      high ||= last.high
    end
    row ||= 0
    col ||= 0
    high ||= 0
    v = virtual_placement(id | (high.to_u32 << 24), pid)
    if v && row < v.rows && col < v.cols
      inline = v.inline
      if row < inline.rows && col < inline.cols
        @terminal.write_image(inline, rows: row..row, cols: col..col)
      else
        @terminal.write(' ')
      end
    else
      @terminal.write(' ')
    end
    @last_placeholder = LastPlaceholder.new(id, pid, row, col, high, @terminal.cursor)
  end

  private def placeholder_color(c : Color) : UInt32?
    if c.true?
      c.value & 0xffffff
    elsif index = c.index
      index.to_u32
    end
  end

  private def virtual_placement(id : UInt32, pid : UInt32) : Terminal::ImageStore::Virtual?
    @terminal.image_store.virtual?(id, pid)
  end

  private def reset_kitty : Nil
    @kitty_pending = nil
    @kitty_data.clear
    @placeholder = nil
    @last_placeholder = nil
  end
end
