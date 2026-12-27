module VTUtil
  class Terminal
    # Holds a picture to show on terminals (`Terminal#place_image`): one frame,
    # or several that play as an animation. Pixels are straight RGBA, four bytes
    # each, rows from the top.
    #
    # ```
    # image = VTUtil::Terminal::Image.read("logo.png")
    # term.place_image(image, cols: 20)
    # ```
    #
    # One image may show in many places and on several terminals; changing its
    # frames redraws all of them.
    class Image
      # Returns the most bytes the frames of one image may take.
      MAX_BYTES = 320 * 1024 * 1024

      # Returns the decoder `.decode` hands data to that is not PNG, nil when
      # there is none. It returns nil for data it cannot decode.
      class_property decoder : Proc(Bytes, Image?)? = nil

      # Returns the states of an animation.
      enum Playback
        # One frame shows.
        Stopped
        # Plays and waits at the last frame for more frames.
        Loading
        # Plays and starts over.
        Running
      end

      # One picture of an animation and how long it shows, in milliseconds;
      # playing skips frames of 0.
      private record Frame, pixels : Bytes, gap : Int32

      getter width : Int32
      getter height : Int32
      # Returns the index of the frame shown.
      getter current = 0
      # Returns a number that changes with the pixels shown.
      getter version = 0_u64
      getter playback = Playback::Stopped
      # Returns how often the animation plays, 0 for no end.
      getter loops = 0

      # Sets how often the animation plays, 0 for no end, without starting
      # it.
      def loops=(loops : Int32) : Int32
        @loops = Math.max(loops, 0)
      end

      @frames : Array(Frame)
      @loop = 0
      # When the frame shown came up (`VTUtil.now_ms`).
      @shown_at : Float64? = nil
      # What shows the image and hears of its changes.
      @holders = [] of Graphics

      # Returns an image of *width* x *height* pixels, copied from *pixels*.
      #
      # Raises `ArgumentError` when the size is not positive or *pixels* holds
      # too little.
      def initialize(@width : Int32, @height : Int32, pixels : Bytes, gap : Int32 = 0)
        raise ArgumentError.new("image size #{width}x#{height}") unless width > 0 && height > 0
        raise ArgumentError.new("image too large") if width.to_i64 * height * 4 > MAX_BYTES
        @frames = [] of Frame
        @frames << Frame.new(own(pixels), Math.max(gap, 0))
      end

      # Returns an image of *width* x *height* pixels that are palette indices,
      # one byte each, or two with *alpha*: the index, then its opacity.
      # Terminals draw it in their colors and again when these change: 0-247
      # the palette, 248 the default background, 249 the foreground, 250 and
      # 251 the selection's background and text, 252 the cursor, 253 its text,
      # 254 and 255 the foreground. It has one frame.
      #
      # ```
      # stripes = VTUtil::Terminal::Image.indexed(2, 1, Bytes[1, 249])
      # ```
      def self.indexed(width : Int32, height : Int32, indexes : Bytes, *, alpha : Bool = false) : Image
        count = width.to_i64 * height
        raise ArgumentError.new("image size #{width}x#{height}") unless width > 0 && height > 0
        raise ArgumentError.new("image too large") if count * 4 > MAX_BYTES
        size = alpha ? 2 : 1
        raise ArgumentError.new("image needs #{count * size} bytes") if indexes.size < count * size
        pairs = Bytes.new(count.to_i32 * 2, 255_u8)
        count.to_i32.times do |i|
          pairs[i * 2] = indexes[i * size]
          pairs[i * 2 + 1] = indexes[i * 2 + 1] if alpha
        end
        image = new(width, height, Bytes.new(count.to_i32 * 4))
        image.indexes = pairs
        image.indexed_alpha = alpha
        image
      end

      # Returns the palette index and opacity of each pixel, two bytes each, of
      # an image made by `.indexed`; nil for others.
      getter indexes : Bytes? = nil

      # :nodoc:
      setter indexes : Bytes?
      # :nodoc:
      # Whether `.indexed` was given opacities.
      property? indexed_alpha = false

      # :nodoc:
      # Draws the indices in *colors*.
      def recolor(colors : Colors) : Nil
        return unless pairs = @indexes
        table = (0..255).map { |i| Image.index_rgb(colors, i) }
        pixels = @frames[0].pixels
        (pairs.size // 2).times do |i|
          r, g, b = table[pairs[i * 2]]
          pixels[i * 4] = r
          pixels[i * 4 + 1] = g
          pixels[i * 4 + 2] = b
          pixels[i * 4 + 3] = pairs[i * 2 + 1]
        end
        redrawn(0)
      end

      # The color index *i* of an indexed image stands for in *colors*.
      protected def self.index_rgb(colors : Colors, i : Int32) : Palette::RGB
        case i
        when 0..247 then colors[i]
        when 248    then colors.background
        when 250    then colors.selection_background || colors.foreground
        when 251    then colors.selection_foreground || colors.background
        when 252    then colors.cursor
        when 253    then colors.cursor_text
        else             colors.foreground
        end
      end

      # Returns an image of *width* x *height* opaque pixels from *pixels*,
      # three bytes each (red, green, blue).
      def self.rgb(width : Int32, height : Int32, pixels : Bytes) : Image
        count = width.to_i64 * height
        raise ArgumentError.new("image size #{width}x#{height}") unless width > 0 && height > 0
        raise ArgumentError.new("image too large") if count * 4 > MAX_BYTES
        raise ArgumentError.new("image needs #{count * 3} bytes") if pixels.size < count * 3
        rgba = Bytes.new(count.to_i32 * 4, 255_u8)
        count.to_i32.times { |i| pixels[i * 3, 3].copy_to(rgba + i * 4) }
        new(width, height, rgba)
      end

      # Returns the image encoded in *data*: PNG, or what `.decoder` takes;
      # nil when it cannot be decoded.
      def self.decode?(data : Bytes) : Image?
        if png = PNG.decode(data)
          return if png.width.to_i64 * png.height * 4 > MAX_BYTES
          new(png.width, png.height, png.rgba)
        else
          decoder.try &.call(data)
        end
      end

      # Returns the image encoded in *data* (see `.decode?`).
      #
      # Raises `ArgumentError` when it cannot be decoded.
      def self.decode(data : Bytes) : Image
        decode?(data) || raise ArgumentError.new("cannot decode the image")
      end

      # Returns the image in the file *path* (see `.decode`).
      def self.read(path : String | Path) : Image
        decode(File.read(path).to_slice)
      end

      # Returns the pixels of the frame shown. Do not write to them; use
      # `#draw`.
      def pixels : Bytes
        @frames[@current].pixels
      end

      def frame_count : Int32
        @frames.size
      end

      # Returns the pixels of frame *index*. Do not write to them; use
      # `#draw`.
      def frame(index : Int32) : Bytes
        @frames[index].pixels
      end

      # Returns how long frame *index* shows while playing, in milliseconds.
      def gap(index : Int32) : Int32
        @frames[index].gap
      end

      # Shows frame *index* for *gap* milliseconds while playing; 0 skips it.
      def set_gap(index : Int32, gap : Int32) : Nil
        @frames[index] = Frame.new(@frames[index].pixels, Math.max(gap, 0))
        changed
      end

      # Appends a frame of the image's size, copied from *pixels*, that shows
      # for *gap* milliseconds; returns its index.
      def add_frame(pixels : Bytes, gap : Int32 = 40) : Int32
        append(own(pixels), gap)
      end

      # Appends a copy of frame *base* that shows for *gap* milliseconds, to
      # `#draw` on; a blank, transparent frame when *base* is nil. Returns its
      # index.
      def add_frame(*, base : Int32? = nil, gap : Int32 = 40) : Int32
        append(base ? @frames[base].pixels.dup : Bytes.new(bytes_per_frame), gap)
      end

      # Removes frame *index*.
      #
      # Raises `ArgumentError` for the last one.
      def delete_frame(index : Int32) : Nil
        raise ArgumentError.new("an image needs a frame") if @frames.size == 1
        index += @frames.size if index < 0
        @frames.delete_at(index)
        if @current > index
          @current -= 1
        elsif @current == index
          present(Math.min(@current, @frames.size - 1), nil)
        end
        changed
      end

      # Draws *source*, *width* x *height* straight RGBA pixels, at *x*, *y* of
      # frame *index*, blended over it or, with *replace*, in place of it. What
      # reaches past the frame is cut off.
      def draw(source : Bytes, x : Int32, y : Int32, width : Int32, height : Int32, *, index : Int32 = @current,
               replace : Bool = false) : Nil
        return if width <= 0 || height <= 0
        raise ArgumentError.new("source needs #{width.to_i64 * height * 4} bytes") if source.size < width.to_i64 * height * 4
        compose(@frames[index].pixels, x, y, source, width, 0, 0, width, height, replace)
        redrawn(index)
      end

      # Draws the *width* x *height* pixels at *from_x*, *from_y* of frame
      # *from* at *x*, *y* of frame *to* (see `#draw`).
      def copy(from : Int32, to : Int32, *, from_x : Int32 = 0, from_y : Int32 = 0, x : Int32 = 0, y : Int32 = 0,
               width : Int32 = @width, height : Int32 = @height, replace : Bool = false) : Nil
        unless from_x >= 0 && from_y >= 0
          raise ArgumentError.new("the source rectangle is out of bounds")
        end
        width = Math.min(width, @width - from_x)
        height = Math.min(height, @height - from_y)
        return if width <= 0 || height <= 0
        source = @frames[from].pixels
        target = @frames[to].pixels
        source = source.dup if source.to_unsafe == target.to_unsafe
        compose(target, x, y, source, @width, from_x, from_y, width, height, replace)
        redrawn(to)
      end

      # Shows frame *index*; a playing animation goes on from it.
      def show(index : Int32) : Nil
        index += @frames.size if index < 0
        raise IndexError.new unless 0 <= index < @frames.size
        present(index, nil) unless index == @current
        changed
      end

      # Plays the frames *loops* times, 0 without end; with *loading* it waits
      # at the last frame for more instead of starting over.
      def play(loops : Int32 = 0, *, loading : Bool = false) : Nil
        @loops = Math.max(loops, 0)
        @loop = 0
        @shown_at = nil if @playback.stopped?
        @playback = loading ? Playback::Loading : Playback::Running
        changed
      end

      # Stops the animation at the frame shown.
      def stop : Nil
        @playback = Playback::Stopped
        changed
      end

      # Returns whether the animation moves on by itself.
      def playing? : Bool
        !@playback.stopped? && @frames.size > 1 && @frames.any?(&.gap.> 0) && (@loops == 0 || @loop < @loops)
      end

      # :nodoc:
      # Moves on to the frame due at *now*; returns the milliseconds until the
      # next one, nil when none comes.
      def advance(now : Float64) : Float64?
        return unless playing?
        due = (@shown_at ||= now) + @frames[@current].gap
        if now >= due
          following = @current
          loop do
            following += 1
            if following == @frames.size
              return if @playback.loading?
              @loop += 1
              return if @loops > 0 && @loop >= @loops
              following = 0
            end
            break if @frames[following].gap > 0
          end
          present(following, now)
          changed
          due = now + @frames[@current].gap
        end
        due - now
      end

      # :nodoc:
      def hold(holder : Graphics) : Nil
        @holders << holder unless @holders.any?(&.same?(holder))
      end

      # :nodoc:
      def release(holder : Graphics) : Nil
        @holders.reject!(&.same?(holder))
      end

      private def changed : Nil
        @holders.each(&.changed)
      end

      private def present(index : Int32, now : Float64?) : Nil
        @current = index
        @shown_at = now
        @version &+= 1
      end

      private def redrawn(index : Int32) : Nil
        index += @frames.size if index < 0
        @version &+= 1 if index == @current
        changed
      end

      private def append(pixels : Bytes, gap : Int32) : Int32
        raise ArgumentError.new("image too large") if (@frames.size + 1).to_i64 * bytes_per_frame > MAX_BYTES
        @frames << Frame.new(pixels, Math.max(gap, 0))
        changed
        @frames.size - 1
      end

      private def bytes_per_frame : Int32
        @width * @height * 4
      end

      private def own(pixels : Bytes) : Bytes
        raise ArgumentError.new("image needs #{bytes_per_frame} bytes") if pixels.size < bytes_per_frame
        pixels[0, bytes_per_frame].dup
      end

      # Draws the *w* x *h* pixels at *sx*, *sy* of *src*, *sw* pixels wide, at
      # *dx*, *dy* of the frame *dst*.
      private def compose(dst : Bytes, dx : Int32, dy : Int32, src : Bytes, sw : Int32, sx : Int32, sy : Int32,
                          w : Int32, h : Int32, replace : Bool) : Nil
        left = Math.max(-dx, 0)
        top = Math.max(-dy, 0)
        right = Math.min(w, @width - dx)
        bottom = Math.min(h, @height - dy)
        return if left >= right || top >= bottom
        (top...bottom).each do |row|
          d = dst + ((dy + row) * @width + dx + left) * 4
          s = src + ((sy + row) * sw + sx + left) * 4
          if replace
            s[0, (right - left) * 4].copy_to(d)
          else
            (right - left).times { |i| blend(d + i * 4, s + i * 4) }
          end
        end
      end

      # Draws the pixel *src* over the pixel *dst*.
      private def blend(dst : Bytes, src : Bytes) : Nil
        sa = src[3].to_i32
        return if sa == 0
        return src[0, 4].copy_to(dst) if sa == 255
        under = dst[3].to_i32 * (255 - sa)
        total = sa * 255 + under
        3.times { |k| dst[k] = ((src[k].to_i32 * sa * 255 + dst[k].to_i32 * under) // total).to_u8 }
        dst[3] = ((total + 127) // 255).to_u8
      end
    end
  end
end
