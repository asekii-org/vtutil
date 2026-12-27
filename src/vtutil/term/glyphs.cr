module VTUtil
  class Terminal
    # Draws a character of its own from SVG paths
    # (`Terminal#register_glyph`).
    #
    # ```
    # heart = VTUtil::Terminal::Glyph.new(view_box: {0.0, 0.0, 24.0, 24.0}) do |g|
    #   g.fill "M12 21C5 15 2 12 2 8a5 5 0 0 1 10-2 5 5 0 0 1 10 2c0 4-3 7-10 13Z", "#ff5566"
    # end
    # term.register_glyph('\u{100000}', heart)
    # term.write('\u{100000}')
    # ```
    class Glyph
      # Returns a color along a gradient: *offset* from 0.0 to 1.0, *color* as
      # `Glyph#fill` takes it, *opacity* from 0.0 to 1.0.
      record Stop, offset : Float64, color : Color | String | Int32 | Nil, opacity : Float64 = 1.0

      # Returns how a gradient goes on past its ends.
      enum Spread
        Pad
        Reflect
        Repeat
      end

      # Holds a paint whose color changes along a line or from a focus to a circle.
      struct Gradient
        # :nodoc:
        getter kind : String
        # :nodoc:
        getter coords : Array(Float64)
        # :nodoc:
        getter stops : Array(Stop)
        # :nodoc:
        getter spread : Spread
        # :nodoc:
        getter transform : Transform?

        private def initialize(@kind, @coords, @stops, @spread, @transform)
        end

        # Returns a gradient along the line from *from* to *to*.
        def self.linear(from : {Float64, Float64}, to : {Float64, Float64}, stops : Array(Stop), *,
                        spread : Spread = Spread::Pad, transform : Transform? = nil) : Gradient
          new("lin", [*from, *to], stops, spread, transform)
        end

        # Returns a gradient from the circle of *focus_radius* around *focus*
        # (nil: *center*) to the one of *radius* around *center*.
        def self.radial(center : {Float64, Float64}, radius : Float64, stops : Array(Stop), *,
                        focus : {Float64, Float64}? = nil, focus_radius : Float64 = 0.0,
                        spread : Spread = Spread::Pad, transform : Transform? = nil) : Gradient
          new("rad", [*(focus || center), focus_radius, *center, radius], stops, spread, transform)
        end
      end

      # Returns an affine transform as SVG's `matrix(a b c d e f)`.
      alias Transform = {Float64, Float64, Float64, Float64, Float64, Float64}

      # Returns what `#fill` and `#stroke` draw in; nil is the text's
      # foreground, a number a color of the xterm palette.
      alias Paint = Color | String | Int32 | Gradient | Nil

      # Returns the rules for what is inside a path.
      enum Rule
        NonZero
        EvenOdd
      end

      # Returns the ends of strokes.
      enum Cap
        Round
        Butt
        Square
      end

      # Returns the corners of strokes.
      enum Join
        Round
        Bevel
        Miter
      end

      # Returns how the view box is sized into the glyph's cells.
      enum Fit
        Contain
        Cover
        Stretch
      end

      # :nodoc:
      getter vector : Glyphs::Vector

      @layers = [] of String

      # Returns the glyph a `vg` *payload* of the glyph protocol describes,
      # placed by the request's *view_box* (`vb`), *fit* and *align* values in
      # *width* cells.
      #
      # Raises `Glyphs::Error` with the reason the protocol replies.
      def self.parse(payload : Bytes | String, view_box : String?, fit : String? = nil, align : String? = nil,
                     width : Int32 = 1) : Glyph
        new(Glyphs::Vector.parse(payload.to_slice, view_box, fit, align, width))
      end

      # :nodoc:
      def initialize(@vector : Glyphs::Vector)
      end

      # Returns a glyph of the layers the block adds, bottom first, in
      # coordinates of *view_box* (x, y, width, height; y down). It takes
      # *width* cells (1 or 2), sized by *fit* and placed by *halign* and
      # *valign*.
      #
      # Raises `ArgumentError` when a path, color or size is not valid or the
      # glyph is too complex.
      def initialize(*, view_box : {Float64, Float64, Float64, Float64}, width : Int32 = 1, fit : Fit = Fit::Contain,
                     halign : Align = Align::Center, valign : Align = Align::Center, & : Glyph ->)
        raise ArgumentError.new("glyph width #{width} not 1 or 2") unless width.in?(1, 2)
        @vector = uninitialized Glyphs::Vector
        yield self
        begin
          @vector = Glyphs::Vector.parse(@layers.join('|').to_slice, view_box.join(' ') { |v| number(v) },
            fit.to_s.downcase, "#{halign.to_s.downcase},#{valign.to_s.downcase}", width)
        rescue ex : Glyphs::Error
          raise ArgumentError.new("invalid glyph: #{ex.reason.to_s.underscore.tr("_", " ")}")
        end
      end

      # Fills the SVG path *path* with *paint*; *opacity* applies to a color.
      def fill(path : String, paint : Paint = nil, *, opacity : Float64 = 1.0, rule : Rule = Rule::NonZero,
               transform : Transform? = nil) : Nil
        layer("fill=#{rule.to_s.downcase},#{paint(paint, opacity)}", transform, path)
      end

      # Draws a line *width* wide along the SVG path *path* in *paint* (see
      # `#fill`); *miter_limit* is for `Join::Miter`.
      def stroke(path : String, width : Float64, paint : Paint = nil, *, opacity : Float64 = 1.0,
                 cap : Cap = Cap::Round, join : Join = Join::Round, miter_limit : Float64 = 4.0,
                 transform : Transform? = nil) : Nil
        styles = String.build do |io|
          io << '/' << cap.to_s.downcase unless cap.round?
          io << '/' << join.to_s.downcase unless join.round?
          io << number(miter_limit) if join.miter?
        end
        layer("stroke=#{number(width)}#{styles},#{paint(paint, opacity)}", transform, path)
      end

      # Cuts the layers the block adds to the inside of the SVG path *path*.
      def clip(path : String, *, rule : Rule = Rule::NonZero, transform : Transform? = nil, & : ->) : Nil
        at = @layers.size
        yield
        count = @layers.size - at
        return if count == 0
        layer("clip=#{count},#{rule.to_s.downcase}", transform, path)
        @layers.insert(at, @layers.pop)
      end

      private def layer(header : String, transform : Transform?, path : String) : Nil
        raise ArgumentError.new("invalid glyph path") if path.includes?('|') || path.includes?(':')
        @layers << String.build do |io|
          io << header
          io << ',' << matrix(transform) if transform
          io << ':' << path.gsub(/\s+/, ' ').strip
        end
      end

      private def paint(paint : Paint, opacity : Float64) : String
        case paint
        in Gradient
          String.build do |io|
            io << paint.kind << '('
            paint.coords.join(io, ' ') { |v, o| o << number(v) }
            io << ' ' << paint.spread.to_s.downcase
            paint.transform.try { |t| io << ' ' << matrix(t) }
            paint.stops.each { |s| io << " /" << number(s.offset) << ' ' << color(s.color, s.opacity) }
            io << ')'
          end
        in Color, String, Int32, Nil
          color(paint, opacity)
        end
      end

      private def color(color : Color | String | Int32 | Nil, opacity : Float64) : String
        opacity = opacity.clamp(0.0, 1.0)
        solid = color ? Pen.color(color) : Color::FOREGROUND
        return opacity == 1.0 ? "fg" : "fg@#{number(opacity)}" if solid == Color::FOREGROUND
        raise ArgumentError.new("a glyph cannot use the color #{solid}") unless rgb = solid.rgb
        "#%02x%02x%02x%02x" % {rgb[0], rgb[1], rgb[2], (opacity * 255).round.to_i}
      end

      private def matrix(transform : Transform) : String
        "m#{transform.join(' ') { |v| number(v) }}"
      end

      # *value* without an exponent, which the glyph's reader may not take.
      private def number(value : Float64) : String
        raise ArgumentError.new("not a finite number") unless value.finite?
        text = "%.6f" % value
        text.rstrip('0').rstrip('.')
      end
    end

    # Returns the characters glyphs can be registered for.
    GLYPH_CHARS = '\u{100000}'..'\u{1003ff}'

    # :nodoc:
    getter glyphs = {} of UInt32 => Glyphs::Vector

    # Shows *glyph* for *char* wherever it is written, also where it already
    # is. Write it like any character; a glyph two cells wide needs a space
    # after it.
    #
    # Raises `ArgumentError` when *char* is not one of `GLYPH_CHARS`.
    def register_glyph(char : Char, glyph : Glyph) : Nil
      raise ArgumentError.new("#{char.inspect} cannot have a glyph") unless GLYPH_CHARS.includes?(char)
      register_glyph(char, glyph.vector)
    end

    # :nodoc:
    def register_glyph(char : Char, vector : Glyphs::Vector) : Nil
      @glyphs[char.ord.to_u32] = vector
      touch
    end

    # Takes the glyph of *char* away.
    def unregister_glyph(char : Char) : Nil
      touch if @glyphs.delete(char.ord.to_u32)
    end

    # Returns whether *char* has a registered glyph.
    def glyph?(char : Char) : Bool
      @glyphs.has_key?(char.ord.to_u32)
    end

    # Takes every registered glyph away.
    def clear_glyphs : Nil
      return if @glyphs.empty?
      @glyphs.clear
      touch
    end
  end
end
