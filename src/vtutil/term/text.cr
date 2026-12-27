module VTUtil
  class Terminal
    # Returns where sized text sits in its block of cells (`#write_sized`).
    enum Align : UInt8
      Start
      End
      Center
    end

    # Writes *text* at the cursor with the pen, as a terminal prints it.
    #
    # Control characters act as they do in a terminal: `\n`, `\v` and `\f`
    # move to the start of the next row, scrolling at the bottom margin, or
    # straight down without `Mode::Newline`; `\r` returns to the left margin; `\t` moves to
    # the next tab stop; `\b` moves back; `\a` rings the bell; SO and SI
    # invoke G1 and G0. Other control characters are dropped.
    def write(text : String) : Nil
      bytes = text.to_slice
      i = 0
      while i < bytes.size
        b = bytes[i]
        if 0x20 <= b < 0x7f
          j = i + 1
          while j < bytes.size && 0x20 <= bytes[j] < 0x7f
            j += 1
          end
          @screen.print_ascii(bytes[i, j - i])
          i = j
        elsif b < 0x20 || b == 0x7f
          control(b)
          i += 1
        else
          reader = Char::Reader.new(text, i)
          @screen.print(reader.current_char.ord.to_u32)
          i += reader.current_char_width
        end
      end
      touch
    end

    # Writes *text* with *pen*, leaving the pen as it was.
    def write(text : String, pen : Pen) : Nil
      with_pen(pen) { write(text) }
    end

    # Writes *text*, printable ASCII only (0x20 to 0x7e), at the cursor; the
    # quickest way to write what comes as bytes.
    def write_ascii(text : Bytes) : Nil
      @screen.print_ascii(text)
      touch
    end

    # Writes *char* at the cursor (see `#write`).
    def write(char : Char) : Nil
      if char.ord < 0x20 || char.ord == 0x7f
        control(char.ord.to_u8)
      else
        @screen.print(char.ord.to_u32)
      end
      touch
    end

    # Writes *text* as one block of `*scale*` rows (1-7), each character
    # *scale* times its size (kitty text sizing, OSC 66).
    #
    # *width* is the block's width in cells at scale 1 (0: the text's own,
    # 1-7 otherwise); *fraction* {numerator, denominator} (both 0-15,
    # numerator below denominator) scales the font further inside the
    # block, aligned by *valign* and *halign*. The cursor moves past the
    # block; at the right margin it wraps first.
    #
    # *part* {column, row, columns, rows} draws only that rectangle of the
    # block, at the cursor, which moves *columns* right; it needs a *width*
    # and must lie inside the block of `*scale* * *width*` x *scale* cells.
    # Pieces of one character next to each other as in its block show it
    # whole; drawing a piece erases the characters it covers, unless it is
    # the same piece drawn again.
    #
    # ```
    # term.write_sized("A", scale: 2, width: 1, part: {0, 1, 2, 1}) # the bottom half
    # ```
    def write_sized(text : String, *, scale : Int32 = 1, width : Int32 = 0, fraction : {Int32, Int32}? = nil,
                    valign : Align = Align::Start, halign : Align = Align::Start,
                    part : {Int32, Int32, Int32, Int32}? = nil) : Nil
      return if text.empty?
      return if part && width <= 0
      num, den = fraction || {0, 0}
      num = num.clamp(0, 15)
      den = den.clamp(0, 15)
      num = den = 0 if num >= den
      @screen.print_sized(text, MultiCell.new(scale: scale.clamp(1, 7).to_u8, width: width.clamp(0, 7).to_u8,
        num: num.to_u8, den: den.to_u8, valign: valign.value, halign: halign.value), part)
      touch
    end

    # Writes the character before the cursor *count* more times (REP);
    # nothing when there is none.
    def repeat(count : Int32 = 1) : Nil
      c = @screen.cursor
      x = c.pending? ? c.x : c.x - 1
      return if x < 0
      cell = @screen.cell(x, c.y)
      return if cell.rune == 0 || cell.attr.wdummy?
      count.clamp(0, 65535).times { @screen.print(cell.rune) }
      touch
    end

    # Returns the hyperlink text is written with, nil when none.
    def link : Link?
      @screen.link
    end

    # Makes the text written next a hyperlink to *uri* (OSC 8), nil ends
    # it. Cells of the same *id* (and URI) are one link where they are
    # apart.
    def link=(uri : String?) : String?
      @screen.link = uri.try { |u| u.empty? ? nil : Link.new("", u) }
      uri
    end

    # Makes the text written next the hyperlink *link* (see `#link=`).
    def link=(link : Link) : Link
      @screen.link = link
    end

    # Makes the text the block writes a hyperlink to *uri* with *id* (see
    # `#link=`), then ends it.
    def link(uri : String, id : String = "", & : self ->) : Nil
      saved = @screen.link
      @screen.link = Link.new(id, uri)
      begin
        yield self
      ensure
        @screen.link = saved
      end
    end

    # Returns whether text written next is protected from selective erases.
    def protected? : Bool
      @screen.cursor.guarded?
    end

    # Protects the text written next from selective erases (DECSCA).
    def protected=(on : Bool) : Bool
      @screen.guarded = on
    end

    # Puts character set *set* into slot *slot* (0-3, G0-G3; SCS).
    def designate(slot : Int32, set : Charset) : Nil
      raise ArgumentError.new("slot #{slot} not in 0-3") unless 0 <= slot <= 3
      cs = @screen.charsets
      cs[slot] = set
      @screen.charsets = cs
    end

    # Invokes slot *slot* (0-3) for the characters written next: 0 is SI
    # (LS0), 1 SO (LS1), 2 LS2, 3 LS3.
    def invoke(slot : Int32) : Nil
      raise ArgumentError.new("slot #{slot} not in 0-3") unless 0 <= slot <= 3
      cs = @screen.charsets
      cs.gl = slot
      @screen.charsets = cs
    end

    # Invokes slot *slot* (2 or 3) for the next character only (SS2, SS3).
    def single_shift(slot : Int32) : Nil
      raise ArgumentError.new("slot #{slot} not 2 or 3") unless slot.in?(2, 3)
      cs = @screen.charsets
      cs.single = slot
      @screen.charsets = cs
    end

    # Returns the character sets designated and invoked (DECCIR).
    def charsets : CharsetState
      @screen.charsets
    end

    # Designates and invokes the character sets of *charsets* at once
    # (DECRSPS).
    def charsets=(charsets : CharsetState) : CharsetState
      @screen.charsets = charsets
    end

    # Runs C0 control *byte* as a terminal does.
    private def control(byte : UInt8) : Nil
      case byte
      when 0x07 then bell
      when 0x08 then @screen.backspace
      when 0x09 then @screen.tab
      when 0x0a, 0x0b, 0x0c
        @screen.index
        @screen.carriage_return if @modes[Mode::Newline]
      when 0x0d then @screen.carriage_return
      when 0x0e then invoke(1)
      when 0x0f then invoke(0)
      end
    end
  end
end
