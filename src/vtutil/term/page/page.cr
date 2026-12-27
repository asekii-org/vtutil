require "./lz4"
require "./cell"
require "./style"

module VTUtil
  class Terminal
    # :nodoc:
    # Flags of a stored row.
    @[Flags]
    enum RowFlags : UInt32
      # The text goes on on the next row (autowrap).
      Wrapped
      # The row goes on from the row before.
      Continued
      # Changed since the view last read it.
      Dirty
      # DECDWL: double width.
      DoubleWidth
      # DECDHL: top half of double height (and width).
      DoubleTop
      # DECDHL: bottom half of double height (and width).
      DoubleBottom
      # OSC 133 A: a prompt starts on this row.
      Prompt
      # OSC 133 C: command output starts on this row.
      Output
      # OSC 133 D with a status other than 0, on the row of the prompt.
      Failed
      # OSC 133 A `k=s` or P `k=s|c`: a secondary prompt starts on this row.
      SecondaryPrompt
      # OSC 1337 SetMark: the user can jump to this row.
      Mark
      # OSC 3008 start: a context starts on this row.
      ContextStart

      SIZE = DoubleWidth | DoubleTop | DoubleBottom
      # The marks of what starts on the row, which a reflow keeps with its text.
      MARKS = Prompt | Output | Failed | SecondaryPrompt | Mark | ContextStart

      # The marks among these flags as a cell tells them.
      def line_mark : LineMark
        mark = LineMark::None
        return mark if (self & MARKS).none?
        { {Prompt, LineMark::Prompt}, {Output, LineMark::Output}, {Failed, LineMark::Failed},
         {SecondaryPrompt, LineMark::Continuation}, {Mark, LineMark::Mark},
         {ContextStart, LineMark::ContextStart} }.each { |(flag, told)| mark |= told if includes?(flag) }
        mark
      end
    end

    # :nodoc:
    # The cell blocks of compressed pages, kept for new pages, the scratch
    # space to compress pages in and the pages decompressed again. Each
    # `PageList` has its own, so terminals on different threads share
    # nothing.
    class CellPool
      # Blocks kept for reuse.
      private KEEP = 2
      # Pages decompressed again that stay so; reading further compresses
      # the one decompressed longest ago.
      private THAWED = 4

      @spare = [] of Slice(Packed)
      @spare_clusters = [] of Hash(Int32, String)
      @thawed = Deque(Page).new
      @scratch = Bytes.empty
      @lz4 = LZ4::HashTable.new

      # Returns a block of *size* blank cells.
      def take(size : Int32) : Slice(Packed)
        if cells = @spare.pop?
          return cells.fill(Packed::EMPTY) if cells.size == size
          # The width changed: blocks of the old size fit no page now.
          @spare.clear
        end
        Slice(Packed).new(size, Packed::EMPTY)
      end

      # Keeps *cells*, which nothing else may use any more, for `#take`.
      def give(cells : Slice(Packed)) : Nil
        @spare << cells if @spare.size < KEEP
      end

      # Returns an empty cluster map, one a released page used when kept.
      def take_clusters : Hash(Int32, String)
        @spare_clusters.pop? || {} of Int32 => String
      end

      # Keeps *clusters*, which nothing else may use any more, emptied for
      # `#take_clusters`; their buffers stay, so the next page's map does
      # not grow again from nothing.
      def give_clusters(clusters : Hash(Int32, String)) : Nil
        @spare_clusters << clusters.clear if @spare_clusters.size < KEEP
      end

      # Returns *raw* compressed.
      def compress(raw : Bytes) : Bytes
        bound = LZ4.compress_bound(raw.size)
        @scratch = Bytes.new(bound) if @scratch.size < bound
        n = LZ4.compress(raw, @scratch, @lz4)
        @scratch[0, n].dup
      end

      # Notes that *page* was decompressed, compressing the page
      # decompressed longest ago once more than `THAWED` are.
      def thawed(page : Page) : Nil
        @thawed.delete(page)
        @thawed << page
        @thawed.shift.freeze if @thawed.size > THAWED
      end
    end

    # :nodoc:
    # What is known of a command, kept on the row its output starts on. Its
    # page drops it with the row; the terminal updates the one that runs.
    class CommandMark
      getter id : Int64
      property command_line : String?
      property exit_code : Int32? = nil
      property? running = true
      # Whether the output starts on the row of the command's own prompt,
      # rather than on a row the next prompt may share.
      getter? inline : Bool

      def initialize(@id : Int64, @command_line : String?, @inline : Bool)
      end
    end

    # :nodoc:
    # A block of rows of one width with their own styles and clusters. Rows
    # point at blocks of cells, so rows of a page swap without copying
    # cells. Pages away from the screen are compressed (`#freeze`) and
    # decompressed on access.
    class Page
      # Cells a page holds.
      CELLS = 16384

      getter cols : Int32
      # Rows the page has room for.
      getter capacity : Int32
      # Rows in use.
      getter size = 0
      property prev : Page? = nil
      property next : Page? = nil
      getter styles = StyleSet.new(Style::DEFAULT)
      getter links = LinkSet.new(NO_LINK)
      @clusters : Hash(Int32, String)
      @multis = {} of Int32 => MultiCell
      # The commands whose output starts on a row, and the column where one
      # ends on it, by the row's cell block, so they go where the row goes.
      @command_starts = {} of Int32 => CommandMark
      @command_ends = {} of Int32 => {Int32, CommandMark}
      # Per row: `RowFlags` in the low half, the cell block in the high half.
      @rows : Slice(UInt64)
      @cells : Slice(Packed)
      @frozen : Bytes? = nil
      @pool : CellPool?

      def self.capacity_for(cols : Int32) : Int32
        Math.max(CELLS // Math.max(cols, 1), 1)
      end

      # Pages with a *pool* take their cells from it and can be frozen.
      def initialize(@cols : Int32, @capacity : Int32 = Page.capacity_for(cols), @pool : CellPool? = nil)
        @rows = Slice(UInt64).new(@capacity) { |i| i.to_u64 << 32 }
        @cells = new_cells
        @clusters = @pool.try(&.take_clusters) || {} of Int32 => String
      end

      private def new_cells : Slice(Packed)
        size = @capacity * @cols
        @pool.try(&.take(size)) || Slice(Packed).new(size, Packed::EMPTY)
      end

      def full? : Bool
        @size == @capacity
      end

      def empty? : Bool
        @size == 0
      end

      # Takes the next free row, blank, and returns its index.
      def add_row : Int32
        raise IndexError.new("page full") if full?
        @size += 1
        r = @size - 1
        @rows[r] = (@rows[r] & 0xffff_ffff_0000_0000_u64) | RowFlags::Dirty.value
        r
      end

      # Gives back the last *n* rows, blanking them.
      def drop_rows(n : Int32) : Nil
        n.times do
          r = @size - 1
          clear(r, 0, @cols, Packed::EMPTY)
          forget_commands(r)
          @rows[r] = @rows[r] & 0xffff_ffff_0000_0000_u64
          @size -= 1
        end
      end

      @[AlwaysInline]
      def flags(r : Int32) : RowFlags
        RowFlags.new((@rows[r] & 0xffff_ffff_u64).to_u32!)
      end

      @[AlwaysInline]
      def flags=(value : {Int32, RowFlags}) : {Int32, RowFlags}
        r, f = value
        @rows[r] = (@rows[r] & 0xffff_ffff_0000_0000_u64) | f.value
        value
      end

      def set_flags(r : Int32, f : RowFlags) : Nil
        self.flags = {r, f}
      end

      def flag(r : Int32, f : RowFlags, on : Bool) : Nil
        set_flags(r, on ? flags(r) | f : flags(r) & ~f)
      end

      def dirty(r : Int32) : Nil
        @rows[r] |= RowFlags::Dirty.value
      end

      # Whether a command's output starts on a row of the page.
      def commands? : Bool
        !@command_starts.empty?
      end

      # Returns the command whose output starts on row *r*.
      def command_start(r : Int32) : CommandMark?
        @command_starts[block(r)]? unless @command_starts.empty?
      end

      def set_command_start(r : Int32, mark : CommandMark) : Nil
        @command_starts[block(r)] = mark
      end

      # Returns the column before which a command's output ends on row *r*,
      # and the command.
      def command_end(r : Int32) : {Int32, CommandMark}?
        @command_ends[block(r)]? unless @command_ends.empty?
      end

      def set_command_end(r : Int32, col : Int32, mark : CommandMark) : Nil
        @command_ends[block(r)] = {col, mark}
      end

      def forget_commands(r : Int32) : Nil
        @command_starts.delete(block(r)) unless @command_starts.empty?
        @command_ends.delete(block(r)) unless @command_ends.empty?
      end

      # Gives row *dr* of *dst* the commands of row *sr* of *src*.
      def self.copy_commands(src : Page, sr : Int32, dst : Page, dr : Int32) : Nil
        start = src.command_start(sr)
        stop = src.command_end(sr)
        dst.forget_commands(dr)
        dst.set_command_start(dr, start) if start
        dst.set_command_end(dr, *stop) if stop
      end

      @[AlwaysInline]
      private def block(r : Int32) : Int32
        (@rows[r] >> 32).to_i32!
      end

      @[AlwaysInline]
      private def base(r : Int32) : Int32
        block(r) * @cols
      end

      # Returns the cells of row *r*. Writes go through `#write`.
      def row(r : Int32) : Slice(Packed)
        thaw
        @cells[base(r), @cols]
      end

      @[AlwaysInline]
      def [](r : Int32, c : Int32) : Packed
        thaw
        @cells.unsafe_fetch(base(r) + c)
      end

      # Stores *cell* at row *r*, column *c*, counting its style and link
      # and dropping the old cell's style, link, cluster and multicell.
      def write(r : Int32, c : Int32, cell : Packed) : Nil
        thaw
        i = base(r) + c
        old = @cells.unsafe_fetch(i)
        @clusters.delete(i) if old.cluster?
        @multis.delete(i) if old.multi?
        @styles.retain(cell.style)
        @styles.release(old.style)
        @links.retain(cell.link)
        @links.release(old.link)
        @cells[i] = cell.with_cluster(false).with_multi(false)
        @rows[r] |= RowFlags::Dirty.value
      end

      # Writes the ASCII *text* from column *c* of row *r* in style *style*
      # with link *link*, protected with *guarded*.
      def write_ascii(r : Int32, c : Int32, text : Bytes, style : UInt16, guarded : Bool, link : UInt16 = 0_u16) : Nil
        thaw
        i = base(r) + c
        text.each do |b|
          old = @cells.unsafe_fetch(i)
          @clusters.delete(i) if old.cluster?
          @multis.delete(i) if old.multi?
          unless old.style == style
            @styles.retain(style)
            @styles.release(old.style)
          end
          unless old.link == link
            @links.retain(link)
            @links.release(old.link)
          end
          @cells[i] = Packed.new(b.to_u32, style, Width::Narrow, guarded, link)
          i += 1
        end
        @rows[r] |= RowFlags::Dirty.value
      end

      # Changes the style of the cell at *r*, *c* to *style* (an id of this
      # page), keeping its text.
      def restyle(r : Int32, c : Int32, style : UInt16) : Nil
        thaw
        i = base(r) + c
        old = @cells.unsafe_fetch(i)
        return if old.style == style
        @styles.retain(style)
        @styles.release(old.style)
        @cells[i] = old.with_style(style)
        @rows[r] |= RowFlags::Dirty.value
      end

      # Sets the protection flag of the cell at *r*, *c*.
      def protect(r : Int32, c : Int32, on : Bool) : Nil
        thaw
        i = base(r) + c
        @cells[i] = @cells.unsafe_fetch(i).with_protected(on)
      end

      # Writes *cell* to columns *c0* up to *c1* of row *r*.
      def clear(r : Int32, c0 : Int32, c1 : Int32, cell : Packed) : Nil
        (c0...c1).each { |c| write(r, c, cell) }
      end

      # Returns the whole grapheme cluster of the cell at *r*, *c*, nil when
      # it holds one code point.
      def cluster(r : Int32, c : Int32) : String?
        @clusters[base(r) + c]? if self[r, c].cluster?
      end

      # Gives the cell at *r*, *c* the grapheme cluster *text*.
      def set_cluster(r : Int32, c : Int32, text : String) : Nil
        thaw
        i = base(r) + c
        @clusters[i] = text
        @cells[i] = @cells.unsafe_fetch(i).with_cluster(true)
      end

      # Returns the text sizing block place of the cell at *r*, *c*, nil when
      # it is not in one.
      def multi(r : Int32, c : Int32) : MultiCell?
        @multis[base(r) + c]? if self[r, c].multi?
      end

      # Whether the cell at *r*, *c* holds the text of its character: the
      # head of a piece not joined to another of the same character left of
      # it or above it (in this page) as in its block.
      def text_head?(r : Int32, c : Int32) : Bool
        return true unless m = multi(r, c)
        return false unless m.head?
        return true if m.origin?
        left = c > 0 ? multi(r, c - 1) : nil
        return false if left && left.same_character?(m) && left.dx == m.dx - 1 && left.dy == m.dy
        up = r > 0 ? multi(r - 1, c) : nil
        !(up && up.same_character?(m) && up.dx == m.dx && up.dy == m.dy - 1)
      end

      # Puts the cell at *r*, *c* in a text sizing block at place *m*.
      def set_multi(r : Int32, c : Int32, m : MultiCell) : Nil
        thaw
        i = base(r) + c
        @multis[i] = m
        @cells[i] = @cells.unsafe_fetch(i).with_multi(true)
      end

      # Swaps rows *a* and *b* with their flags, marking both changed.
      def swap(a : Int32, b : Int32) : Nil
        @rows[a], @rows[b] = @rows[b], @rows[a]
        dirty(a)
        dirty(b)
      end

      # Copies the cell at *sr*, *sc* of *src* to *dr*, *dc* of *dst*, with
      # its style, link, cluster and multicell.
      def self.copy(src : Page, sr : Int32, sc : Int32, dst : Page, dr : Int32, dc : Int32) : Nil
        cell = src[sr, sc]
        text = src.cluster(sr, sc)
        multi = src.multi(sr, sc)
        unless src.same?(dst)
          cell = cell.with_style(dst.styles.intern(src.styles[cell.style])) unless cell.style == 0
          cell = cell.with_link(dst.links.intern(src.links[cell.link])) unless cell.link == 0
        end
        dst.write(dr, dc, cell)
        dst.set_cluster(dr, dc, text) if text
        dst.set_multi(dr, dc, multi) if multi
      end

      def frozen? : Bool
        !@frozen.nil?
      end

      # Compresses the cells, giving their block back to the pool; the next
      # access decompresses them, and the pool compresses them again once
      # other pages were decompressed. Does nothing without a pool.
      def freeze : Nil
        return if @frozen
        return unless pool = @pool
        raw = @cells.to_unsafe.as(UInt8*).to_slice(@cells.size * sizeof(Packed))
        @frozen = pool.compress(raw)
        pool.give(@cells)
        @cells = Slice(Packed).empty
      end

      # Gives the cells back to the pool once the page left its list. Any
      # later access finds the page blank.
      def release : Nil
        return unless pool = @pool
        unless @clusters.empty?
          pool.give_clusters(@clusters)
          @clusters = {} of Int32 => String
        end
        return if @frozen
        pool.give(@cells)
        @cells = Slice(Packed).empty
        @frozen = Bytes.empty
      end

      @[AlwaysInline]
      private def thaw : Nil
        unfreeze if @frozen
      end

      private def unfreeze : Nil
        return unless data = @frozen
        @cells = new_cells
        LZ4.decompress(data, @cells.to_unsafe.as(UInt8*).to_slice(@cells.size * sizeof(Packed))) unless data.empty?
        @frozen = nil
        @pool.try &.thawed(self)
      end
    end
  end
end
