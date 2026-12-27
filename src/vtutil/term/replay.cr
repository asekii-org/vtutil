module VTUtil
  class Terminal
    struct Style
      # :nodoc:
      # Writes the SGR parameters that set this style from the default one.
      def sgr(io : IO) : Nil
        io << '0'
        a = attr
        io << ";1" if a.bold?
        io << ";2" if a.faint?
        io << ";3" if a.italic?
        case a.underline_style
        when .none?
        when .single? then io << ";4"
        when .double? then io << ";21"
        else               io << ";4:" << a.underline_style.value
        end
        io << ";5" if a.blink?
        io << ";7" if a.reverse?
        io << ";8" if a.invisible?
        io << ";9" if a.struck?
        io << ";53" if overline
        sgr_color(io, fg, 30, 38) unless fg == Palette::FOREGROUND
        sgr_color(io, bg, 40, 48) unless bg == Palette::BACKGROUND
        sgr_color(io, ul, -1, 58) unless ul == Palette::UNSET
      end

      private def sgr_color(io : IO, c : UInt32, base : Int32, ext : Int32) : Nil
        if TrueColor.true?(c)
          io << ';' << ext << ":2::" << ((c >> 16) & 0xff) << ':' << ((c >> 8) & 0xff) << ':' << (c & 0xff)
        elsif c < 8 && base > 0
          io << ';' << base + c
        elsif c < 16 && base > 0
          io << ';' << base + 60 + c - 8
        else
          io << ';' << ext << ":5:" << c
        end
      end
    end

    # :nodoc:
    # Writes the rows of the page in use, or of the alternate screen with
    # *alternate*, with its history unless *history* is false, and then its
    # cursor, as the escape sequences that recreate them in a fresh terminal
    # of the same size: styles, hyperlinks, wide and sized text, wraps, line
    # sizes, shell integration marks (prompts with *click_events*) and the
    # commands with their ends. *placements* writes the images placed
    # on each row, called with the cursor on that row.
    def replay(io : IO, *, history : Bool = true, alternate : Bool = false, click_events : Int32 = 0,
               placements : Proc(Placement, Nil)? = nil) : Nil
      screen = alternate ? @alt : @pages[@page]
      list = screen.list
      Replay.new(io, self, list, click_events, placements).write(history ? list.first_shown : list.active_top, screen.cursor)
    end

    # Writes rows as the escape sequences that recreate them.
    private class Replay
      @style = Style::DEFAULT
      @link : Link? = nil
      @guarded = false
      # The column the cursor is at, and whether the next print wraps.
      @x = 0
      @pending = false
      # Whether the cursor entered the row being written by wrapping.
      @carry = false

      def initialize(@io : IO, @terminal : Terminal, @list : PageList, @click_events : Int32,
                     @placements : Proc(Placement, Nil)?)
      end

      def write(first : Int32, cursor : Cursor) : Nil
        last = @list.active_top + @list.rows - 1
        (first..last).each do |i|
          row(@list.at(i), i, i == last ? nil : @list.at(i + 1))
        end
        place_cursor(cursor)
      end

      # Writes *ref*, ending so that *after*, the row below, continues it
      # when *ref* wrapped.
      private def row(ref : Ref, index : Int32, after : Ref?) : Nil
        page = ref.page
        width = @terminal.row_width(ref)
        start_row
        size = ref.flags & RowFlags::SIZE
        sized = !size.none?
        if sized && !@carry
          @io << LINE_SIZES[size]
          sized = false
        end
        width.times do |x|
          cell = ref[x]
          next if cell.width.tail?
          if m = page.multi(ref.row, x)
            sized_cell(ref, x, m) if m.head?
          elsif cell.width.head?
            blank_cell(ref, x) unless x == width - 1 && wide_wrap?(ref, after)
          elsif cell.blank?
            blank_cell(ref, x) unless cell.style == 0
          else
            print_cell(ref, x)
          end
          if sized
            @io << LINE_SIZES[size]
            sized = false
          end
        end
        @carry = false
        marks(ref)
        placements(index)
        if after.nil?
        elsif ref.flags.wrapped?
          wrap(ref, width, after)
        else
          pen(Style::DEFAULT, @link, @guarded) unless @style.bg == Palette::BACKGROUND
          @io << "\r\n"
          @x = 0
          @pending = false
        end
      end

      # Writes the images anchored on row *index*.
      private def placements(index : Int32) : Nil
        write = @placements || return
        @terminal.graphics.placements.each do |p|
          write.call(p) if p.list.same?(@list) && p.index == index
        end
      end

      # Whether *ref* wrapped because the first cell of *after* was too wide
      # for its last column.
      private def wide_wrap?(ref : Ref, after : Ref?) : Bool
        !!after && ref.flags.wrapped? && after[0].width.wide? && !after.page.multi(after.row, 0)
      end

      # Moves into the row below a wrapped one with a print, so it wraps,
      # and erases what that print left.
      private def start_row : Nil
        return unless @pending
        pen(Style::DEFAULT, nil, false)
        @io << " \b\e[X"
        @x = 0
        @pending = false
        @carry = true
      end

      # Leaves the cursor so the next print wraps into the row below.
      private def wrap(ref : Ref, width : Int32, after : Ref) : Nil
        return if @pending
        x = width - 1
        move(x)
        if wide_wrap?(ref, after)
          # The wide first cell of *after* prints here and wraps by itself.
          pen(Style::DEFAULT, @link, @guarded) unless @style.bg == Palette::BACKGROUND
          @x = 0
          @carry = true
          return
        end
        pen(ref.page.styles[ref[x].style], nil, false)
        @io << " \e7\e[X\e8"
        @pending = true
      end

      # Writes OSC 133 D where the output of the command of *stop* ended.
      private def output_end(ref : Ref, stop : {Int32, CommandMark}) : Nil
        col, command = stop
        # After the last column the cursor waits to wrap, as it did then.
        move(col) if col < @terminal.row_width(ref)
        @io << "\e]133;D"
        command.exit_code.try { |code| @io << ';' << code }
        @io << "\e\\"
      end

      # Writes OSC 133 C with the command line of *command* when known.
      private def output_start(command : CommandMark?) : Nil
        @io << "\e]133;C"
        command.try(&.command_line).try { |line| @io << ";cmdline_url=" << URI.encode_path_segment(line) }
        @io << "\e\\"
      end

      # Writes the shell integration marks of *ref*, in the order they came:
      # the end of a command, one without output, the prompt after them.
      private def marks(ref : Ref) : Nil
        flags = ref.flags
        start = ref.page.command_start(ref.row)
        stop = ref.page.command_end(ref.row)
        own = !!start && !!stop && stop[1].same?(start)
        output_end(ref, stop) if stop && !own
        before = flags.output? && !!start && !start.inline?
        if before
          output_start(start)
          output_end(ref, stop) if stop && own
        end
        if flags.prompt?
          @io << (@click_events == 0 ? "\e]133;A\e\\" : "\e]133;A;click_events=#{@click_events}\e\\")
        end
        @io << "\e]133;A;k=s\e\\" if flags.secondary_prompt?
        @io << "\e]133;D;1\e\\" if flags.failed?
        if flags.output? && !before
          output_start(start)
          output_end(ref, stop) if stop && own
        end
        @io << "\e]1337;SetMark\e\\" if flags.mark?
      end

      private def print_cell(ref : Ref, x : Int32) : Nil
        cell = ref[x]
        page = ref.page
        move(x)
        style = page.styles[cell.style]
        text = page.cluster(ref.row, x)
        if @placements && text && Terminal.placeholder?(cell.rune) && (v = @terminal.image_store.virtual_showing?(style.fg & 0xffffff))
          return placeholder_cell(ref, x, style, text, v)
        end
        pen(style, cell.link == 0 ? nil : page.links[cell.link], cell.protected?)
        if text
          @io << text
        else
          @io << cell.rune.unsafe_chr
        end
        advance(cell.width.wide? ? 2 : 1, ref)
      end

      # Writes a cell showing part of virtual placement *v* as kitty
      # graphics names it: the image id in the foreground, its high byte in a
      # third mark, the placement id in the underline color.
      private def placeholder_cell(ref : Ref, x : Int32, style : Style, text : String, v : ImageStore::Virtual) : Nil
        id = v.image_id
        ul = v.id == 0 ? Palette::UNSET : TrueColor.pack((v.id >> 16) & 0xff, (v.id >> 8) & 0xff, v.id & 0xff)
        pen(Style.new(fg: TrueColor.pack((id >> 16) & 0xff, (id >> 8) & 0xff, id & 0xff), bg: style.bg, ul: ul), nil, false)
        @io << text
        @io << INDEX_MARKS[id >> 24].unsafe_chr unless id >> 24 == 0
        advance(1, ref)
      end

      private def sized_cell(ref : Ref, x : Int32, m : MultiCell) : Nil
        cell = ref[x]
        page = ref.page
        move(x)
        pen(page.styles[cell.style], cell.link == 0 ? nil : page.links[cell.link], cell.protected?)
        @io << "\e]66;s=" << m.scale << ":w=" << m.width
        @io << ":n=" << m.num << ":d=" << m.den unless m.den == 0
        @io << ":v=" << m.valign unless m.valign == 0
        @io << ":h=" << m.halign unless m.halign == 0
        px, py, pc, pr = m.part
        @io << ":x=" << px << ":y=" << py << ":c=" << pc << ":r=" << pr unless m.whole?
        @io << ';' << (page.cluster(ref.row, x) || cell.rune.unsafe_chr) << "\e\\"
        advance(m.whole? ? m.cols.to_i : pc, ref)
      end

      # Erases the cell at *x* in its style's background.
      private def blank_cell(ref : Ref, x : Int32) : Nil
        move(x)
        pen(ref.page.styles[ref[x].style], @link, @guarded)
        @io << "\e[X"
      end

      private def advance(n : Int32, ref : Ref) : Nil
        @x += n
        width = @terminal.row_width(ref)
        if @x >= width
          @x = width - 1
          @pending = true
        end
      end

      private def move(x : Int32) : Nil
        return if @x == x && !@pending
        @io << "\e[" << x + 1 << 'G'
        @x = x
        @pending = false
      end

      # Sets the pen to *style*, *link* and *guarded* where they differ.
      private def pen(style : Style, link : Link?, guarded : Bool) : Nil
        unless style == @style
          @io << "\e["
          style.sgr(@io)
          @io << 'm'
          @style = style
        end
        unless same_link?(link, @link)
          @io << "\e]8;"
          if link
            @io << "id=" << link.id unless link.id.empty?
            @io << ';' << link.uri
          else
            @io << ';'
          end
          @io << "\e\\"
          @link = link
        end
        unless guarded == @guarded
          @io << (guarded ? "\e[1\"q" : "\e[0\"q")
          @guarded = guarded
        end
      end

      private def same_link?(a : Link?, b : Link?) : Bool
        return a.nil? && b.nil? unless a && b
        a.id == b.id && a.uri == b.uri
      end

      # Puts the cursor at *cursor*'s place, wrap state and pen, then sets
      # its visibility and shape.
      private def place_cursor(cursor : Cursor) : Nil
        ref = @list[cursor.y]
        @io << "\e[" << cursor.y + 1 << ';' << cursor.x + 1 << 'H'
        @x = cursor.x
        @pending = false
        if cursor.pending?
          x = cursor.x
          x -= 1 if x > 0 && ref[x].width.tail?
          cell = ref[x]
          @x = -1
          if (m = ref.page.multi(ref.row, x)) && m.head?
            sized_cell(ref, x, m)
          elsif cell.blank? || cell.width.head? || ref.page.multi(ref.row, x)
            move(x)
            pen(ref.page.styles[cell.style], nil, false)
            @io << " \e7\e[X\e8"
          else
            print_cell(ref, x)
          end
        end
        pen(cursor.pen, cursor.link, cursor.guarded?)
        @io << "\e[?25l" unless @terminal.mode?(Mode::CursorVisible)
        @io << "\e[" << @terminal.cursor_style.value << " q" unless @terminal.cursor_style.default?
      end

      # The sequences of `RowFlags::SIZE`: DECDHL top and bottom, DECDWL.
      private LINE_SIZES = {
        RowFlags::DoubleTop    => "\e#3",
        RowFlags::DoubleBottom => "\e#4",
        RowFlags::DoubleWidth  => "\e#6",
      }
    end
  end
end
