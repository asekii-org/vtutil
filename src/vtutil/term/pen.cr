module VTUtil
  class Terminal
    # Returns how text is written: colors, underline and attributes, what
    # SGR sets in a terminal.
    #
    # ```
    # Pen.new(fg: 1, bg: "#202020", bold: true, underline: :curly, underline_color: "orange")
    # ```
    #
    # Colors are palette indices (0-255), which follow `Terminal#colors`, color
    # names or `#rrggbb` strings, or `Color`s.
    struct Pen
      # Returns the pen of a reset terminal: default colors, no attributes.
      DEFAULT = new

      # Returns the colors and attributes as cells keep them.
      getter style : Style

      # Returns a pen with these colors and attributes; *underline_color*
      # nil underlines in the foreground color.
      #
      # Raises `ArgumentError` when a string names no color or an index lies
      # outside 0-255.
      def initialize(*, fg : Color | String | Int32 = Color::FOREGROUND,
                     bg : Color | String | Int32 = Color::BACKGROUND,
                     underline_color : Color | String | Int32 | Nil = nil, bold : Bool = false, faint : Bool = false,
                     italic : Bool = false, underline : UnderlineStyle = UnderlineStyle::None,
                     blink : Bool = false, reverse : Bool = false, invisible : Bool = false,
                     struck : Bool = false, overline : Bool = false)
        attr = Attr::None
        attr |= Attr::Bold if bold
        attr |= Attr::Faint if faint
        attr |= Attr::Italic if italic
        attr |= Attr::Blink if blink
        attr |= Attr::Reverse if reverse
        attr |= Attr::Invisible if invisible
        attr |= Attr::Struck if struck
        attr = attr.with_underline(underline)
        @style = Style.new(Pen.color(fg).value, Pen.color(bg).value,
          underline_color.try { |c| Pen.color(c).value } || Palette::UNSET, attr, overline)
      end

      # Returns a pen of *style*.
      def self.new(style : Style) : Pen
        pen = DEFAULT
        pen.style = style
        pen
      end

      protected setter style : Style

      # :nodoc:
      def self.color(color : Color | String | Int32) : Color
        case color
        in Color  then color
        in String then Color.parse(color)
        in Int32  then Color.index(color)
        end
      end

      def fg : Color
        Color.new(@style.fg)
      end

      def bg : Color
        Color.new(@style.bg)
      end

      # Returns the underline color, nil when it follows the foreground.
      def underline_color : Color?
        Color.new(@style.ul) unless @style.ul == Palette::UNSET
      end

      def underline : UnderlineStyle
        @style.attr.underline_style
      end

      def bold? : Bool
        @style.attr.bold?
      end

      def faint? : Bool
        @style.attr.faint?
      end

      def italic? : Bool
        @style.attr.italic?
      end

      def blink? : Bool
        @style.attr.blink?
      end

      def reverse? : Bool
        @style.attr.reverse?
      end

      def invisible? : Bool
        @style.attr.invisible?
      end

      def struck? : Bool
        @style.attr.struck?
      end

      def overline? : Bool
        @style.overline
      end

      # Returns a copy with the given colors and attributes changed.
      def with(*, fg : Color | String | Int32 = self.fg, bg : Color | String | Int32 = self.bg,
               underline_color : Color | String | Int32 | Nil = self.underline_color,
               bold : Bool = bold?, faint : Bool = faint?, italic : Bool = italic?,
               underline : UnderlineStyle = self.underline, blink : Bool = blink?, reverse : Bool = reverse?,
               invisible : Bool = invisible?, struck : Bool = struck?, overline : Bool = overline?) : Pen
        Pen.new(fg: fg, bg: bg, underline_color: underline_color, bold: bold, faint: faint, italic: italic,
          underline: underline, blink: blink, reverse: reverse, invisible: invisible, struck: struck,
          overline: overline)
      end
    end

    # The most pens `#push_pen` keeps (XTPUSHSGR).
    private PEN_LEVELS = 10

    # Returns the parts of the pen `#push_pen` can save alone.
    @[Flags]
    enum PenParts : UInt16
      Bold
      Faint
      Italic
      # The underline's style and color.
      Underline
      Blink
      Reverse
      Invisible
      Struck
      Overline
      Foreground
      Background
    end

    # The flags of `Style#attr` each part covers.
    private PEN_PART_ATTRS = {
      PenParts::Bold => Attr::Bold, PenParts::Faint => Attr::Faint, PenParts::Italic => Attr::Italic,
      PenParts::Underline => Attr::UL_MASK, PenParts::Blink => Attr::Blink, PenParts::Reverse => Attr::Reverse,
      PenParts::Invisible => Attr::Invisible, PenParts::Struck => Attr::Struck,
    }

    private record SavedPen, style : Style, parts : PenParts

    @pen_stack = [] of SavedPen

    # Returns the pen text is written with.
    def pen : Pen
      Pen.new(@screen.pen)
    end

    # Sets the pen text is written with (SGR).
    def pen=(pen : Pen) : Pen
      @screen.pen = pen.style
      pen
    end

    # Writes with *pen* inside the block, then puts the pen back.
    def with_pen(pen : Pen, & : self ->) : Nil
      saved = @screen.pen
      @screen.pen = pen.style
      begin
        yield self
      ensure
        @screen.pen = saved
      end
    end

    # Saves *parts* of the pen, all by default, on a stack of at most 10
    # (XTPUSHSGR); further pushes are dropped.
    def push_pen(parts : PenParts = PenParts::All) : Nil
      @pen_stack << SavedPen.new(@screen.pen, parts) if @pen_stack.size < PEN_LEVELS
    end

    # Takes back the parts of the pen `#push_pen` saved last, keeping the
    # others (XTPOPSGR); nothing when the stack is empty.
    def pop_pen : Nil
      return unless saved = @pen_stack.pop?
      parts = saved.parts
      if parts == PenParts::All
        @screen.pen = saved.style
        return
      end
      pen = @screen.pen
      mask = Attr::None
      PEN_PART_ATTRS.each { |part, attr| mask |= attr if parts.includes?(part) }
      @screen.pen = pen.copy_with(
        attr: (pen.attr & ~mask) | (saved.style.attr & mask),
        fg: parts.foreground? ? saved.style.fg : pen.fg,
        bg: parts.background? ? saved.style.bg : pen.bg,
        ul: parts.underline? ? saved.style.ul : pen.ul,
        overline: parts.overline? ? saved.style.overline : pen.overline)
    end
  end
end
