require "./types"
require "./utf8"

module VTUtil
  # Cell attribute flags.
  @[Flags]
  enum Attr : UInt16
    Bold
    Faint
    Italic
    Underline
    Blink
    Reverse
    Invisible
    Struck
    Ul0 # underline style bits, see `#underline_style`
    Ul1
    Ul2
    Wrap
    Wide
    Wdummy
    Protected # DECSCA, SPA: selective erases skip the cell

    # :nodoc:
    UL_MASK = Underline | Ul0 | Ul1 | Ul2
    # :nodoc:
    SGR_RESET = Bold | Faint | Italic | UL_MASK | Blink | Reverse | Invisible | Struck
    # :nodoc:
    BOLD_FAINT = Bold | Faint
    # :nodoc:
    # The flags a stored cell keeps itself; the others live in its style.
    CELL_FLAGS = Wrap | Wide | Wdummy | Protected

    # The underline style these flags hold.
    def underline_style : UnderlineStyle
      return UnderlineStyle::None unless underline?
      s = (value >> 8) & 7
      s == 0 ? UnderlineStyle::Single : UnderlineStyle.new(s.to_u8)
    end

    # These flags with underline style *style*.
    def with_underline(style : UnderlineStyle) : Attr
      m = self & ~UL_MASK
      style.none? ? m : m | Underline | Attr.new(style.value.to_u16 << 8)
    end
  end

  # Underline styles, numbered as in SGR `4:n`.
  enum UnderlineStyle : UInt8
    None
    Single
    Double
    Curly
    Dotted
    Dashed
  end

  # Shell integration marks (OSC 133) and contexts (OSC 3008) of a line, in
  # its first cell.
  @[Flags]
  enum LineMark : UInt8
    Prompt       # a prompt starts on this line (OSC 133 ; A)
    Output       # command output starts on this line (OSC 133 ; C)
    Continuation # the prompt or command line goes on on this line (OSC 133 ; A ; k=s)
    Failed       # the command of this prompt failed (OSC 133 ; D ; status)
    ContextStart # a context starts on this line (OSC 3008 ; start)
    Elevated     # written in an `elevate` context
    Remote       # written in a `remote`, `container` or `vm` context
    Mark         # marked to jump to (OSC 1337 ; SetMark)
  end

  # One terminal cell as drawn and inspected: *rune* is its first code
  # point, *cluster* its whole grapheme cluster when it has more code
  # points (nil otherwise), *attr* its flags, *fg* and *bg* its colors
  # (palette index or `TrueColor`), *ul_color* the underline color
  # (`Palette::UNSET`: the foreground), *link* its hyperlink, *overline*,
  # *multicell* its place in a text sizing block and *mark* the shell
  # integration marks of its line (first cell).
  struct Cell
    property rune : Rune
    property attr : Attr
    property cluster : String?
    property fg : UInt32
    property bg : UInt32
    property ul_color : UInt32
    property link : Link?
    property overline : Bool
    property multicell : MultiCell?
    property mark : LineMark

    def initialize(@rune : Rune = 0x20_u32, @attr : Attr = Attr::None, @fg : UInt32 = 0_u32, @bg : UInt32 = 0_u32,
                   @cluster : String? = nil, @mark : LineMark = LineMark::None, @ul_color : UInt32 = Palette::UNSET,
                   @link : Link? = nil, @overline : Bool = false, @multicell : MultiCell? = nil)
    end

    # Writes the text of the cell: its whole grapheme cluster (nothing for
    # the cells of a text sizing block other than its top left one).
    def to_s(io : IO) : Nil
      return if @rune == 0 && @cluster.nil?
      if cluster = @cluster
        io << cluster
      else
        UTF8.encode(@rune, io)
      end
    end

    # Underline style.
    def underline : UnderlineStyle
      @attr.underline_style
    end

    def underline=(style : UnderlineStyle) : UnderlineStyle
      @attr = @attr.with_underline(style)
      style
    end
  end

  # A cell of a text sizing block (kitty's OSC 66): text drawn *scale*
  # times the font size, times *num* / *den* when *den* is set, in a block
  # of *cols* x *scale* cells, aligned in it by *valign* (top, bottom,
  # centered) and *halign* (left, right, centered). *width* is the
  # requested width (0: from the text); *dx*, *dy* are the cell's place
  # in the block.
  #
  # A character can be drawn in pieces, each a rectangle of its block
  # (OSC 66 `x`, `y`, `c`, `r`). A piece's top left cell, its head, holds
  # the text, and *part_cols* x *part_rows* its size (0: to the block's
  # edge); a whole character is the piece whose head is the block's top
  # left cell.
  record MultiCell, scale : UInt8 = 1_u8, width : UInt8 = 0_u8, num : UInt8 = 0_u8, den : UInt8 = 0_u8,
    valign : UInt8 = 0_u8, halign : UInt8 = 0_u8, cols : UInt8 = 1_u8, dx : UInt8 = 0_u8, dy : UInt8 = 0_u8,
    part_cols : UInt8 = 0_u8, part_rows : UInt8 = 0_u8 do
    # Whether this is the block's top left cell.
    def origin? : Bool
      dx == 0 && dy == 0
    end

    # Whether this cell is the head of a piece: it holds the text.
    def head? : Bool
      origin? || part_cols > 0
    end

    # The piece a head starts, in cells of the block: column, row, columns
    # and rows.
    def part : {Int32, Int32, Int32, Int32}
      w = part_cols > 0 ? part_cols.to_i32 : cols.to_i32 - dx
      h = part_rows > 0 ? part_rows.to_i32 : rows - dy
      {dx.to_i32, dy.to_i32, w, h}
    end

    # Whether this is the whole character's head, not a piece's.
    def whole? : Bool
      origin? && (part_cols == 0 || part_cols == cols) && (part_rows == 0 || part_rows == scale)
    end

    # Whether *other* is a cell of the same character: the same block and
    # sizes, anywhere in it.
    def same_character?(other : MultiCell) : Bool
      {scale, width, num, den, valign, halign, cols} ==
        {other.scale, other.width, other.num, other.den, other.valign, other.halign, other.cols}
    end

    # Rows of the block.
    def rows : Int32
      scale.to_i32
    end

    # Factor of the font size the text is drawn at.
    def text_scale : Float64
      den > 0 ? scale * num / den : scale.to_f
    end
  end

  # An OSC 8 hyperlink: its `id` parameter (may be empty), URI and serial.
  # Each link started without an id has its own serial, so it is a link
  # of its own; links with an id have serial 0.
  record Link, id : String, uri : String, serial : UInt32 = 0_u32
end
