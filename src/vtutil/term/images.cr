require "./image"

module VTUtil
  class Terminal
    # Returns where an image shows between the cells' layers.
    enum ImageLayer : UInt8
      # Under the cells' backgrounds: shows where cells have the default one.
      BelowBackground
      # Over the backgrounds, under the text.
      BelowText
      # Over the text.
      AboveText
    end

    # Returns where the cursor goes when an image is placed at it.
    enum ImageCursor
      # Stays where it is.
      Stay
      # Right of the image on its last row.
      After
      # Below the image, in the column it started in.
      Below
    end

    # Holds an image on the screen (`Terminal#place_image`): anchored at a
    # cell, it scrolls with the text and covers `#cols` x `#rows` cells.
    class Placement
      getter image : Image
      getter cols : Int32
      getter rows : Int32
      # Returns the part of the image shown: x, y, width and height in pixels.
      getter source : {Int32, Int32, Int32, Int32}
      # Returns the pixels it is moved right and down from its cell's corner.
      getter offset : {Int32, Int32}
      getter layer : ImageLayer
      # Returns the order among images of the same layer, higher ones on top.
      getter z : Int32
      # Returns whether the image keeps its shape, as large as fits and
      # centered, instead of stretching over its cells.
      getter? contain : Bool
      # Returns the image this one keeps its distance from, nil when it has a
      # cell of its own.
      getter parent : Placement?
      # :nodoc:
      getter list : PageList
      # The cell of an image without a parent.
      @pin : Pin?
      # :nodoc:
      # Columns and rows from the parent's cell.
      getter distance = {0, 0}

      # :nodoc:
      def initialize(@graphics : Graphics, @image : Image, @list : PageList, at : Pin | {Placement, Int32, Int32}, @cols : Int32, @rows : Int32,
                     @source : {Int32, Int32, Int32, Int32}, @offset : {Int32, Int32}, @layer : ImageLayer, @z : Int32,
                     @contain : Bool)
        if at.is_a?(Pin)
          @pin = at
        else
          @parent = at[0]
          @distance = {at[1], at[2]}
        end
      end

      # Removes the image from the screen, with those placed relative to it;
      # nothing when it is gone.
      def remove : Nil
        @graphics.delete(&.same?(self))
      end

      # Returns whether the image is still on the screen or in the history.
      def placed? : Bool
        @graphics.placements.any?(&.same?(self))
      end

      # Returns the column and row of its cell on its screen; the row is negative
      # in the history.
      def cell : {Int32, Int32}
        {col, index - @list.active_top}
      end

      # Moves the image to the cell at column *x*, row *y* of its screen, or of
      # an image with a `#parent`, *x* columns and *y* rows from that one's.
      #
      # Raises `IndexError` outside the screen without a parent.
      def move(x : Int32, y : Int32) : Nil
        return unless placed?
        if pin = @pin
          raise IndexError.new unless 0 <= x < @list.cols && 0 <= y < @list.rows
          @list.untrack(pin)
          @pin = @list.pin(x, y)
        else
          @distance = {x, y}
        end
        @graphics.changed
      end

      # :nodoc:
      # The index of the anchor's row in its list.
      def index : Int32
        if pin = @pin
          @list.index(pin.ref)
        else
          (parent.try(&.index) || 0) + @distance[1]
        end
      end

      # :nodoc:
      def col : Int32
        @pin.try(&.col) || (parent.try(&.col) || 0) + @distance[0]
      end

      # :nodoc:
      # How many images it is placed relative to, through each other.
      def depth : Int32
        parent.try { |image| image.depth + 1 } || 0
      end

      # :nodoc:
      def drop : Nil
        @pin.try { |pin| @list.untrack(pin) }
      end
    end

    # Shows an image in cells instead of at a place
    # (`Terminal#inline_image`): the cells `Terminal#write_image` writes each
    # show their part of it and move, scroll and copy like text.
    class InlineImage
      # Returns the most columns and rows an inline image can have.
      MAX_CELLS = INDEX_MARKS.size

      getter image : Image
      getter cols : Int32
      getter rows : Int32
      # Returns the part of the image shown: x, y, width and height in pixels.
      getter source : {Int32, Int32, Int32, Int32}
      # :nodoc:
      # What the foreground of its cells holds.
      getter id : UInt32

      # :nodoc:
      def initialize(@graphics : Graphics, @id : UInt32, @image : Image, @cols : Int32, @rows : Int32,
                     @source : {Int32, Int32, Int32, Int32})
      end

      # Stops showing the image; its cells turn blank.
      def remove : Nil
        @graphics.delete_inline(self)
      end
    end

    # The character of a cell showing a part of an inline image.
    private PLACEHOLDER = 0x10eeee_u32

    # The combining marks that tell a placeholder's row and column, by index.
    private INDEX_MARKS = {
      0x0305, 0x030D, 0x030E, 0x0310, 0x0312, 0x033D, 0x033E, 0x033F, 0x0346, 0x034A, 0x034B, 0x034C,
      0x0350, 0x0351, 0x0352, 0x0357, 0x035B, 0x0363, 0x0364, 0x0365, 0x0366, 0x0367, 0x0368, 0x0369,
      0x036A, 0x036B, 0x036C, 0x036D, 0x036E, 0x036F, 0x0483, 0x0484, 0x0485, 0x0486, 0x0487, 0x0592,
      0x0593, 0x0594, 0x0595, 0x0597, 0x0598, 0x0599, 0x059C, 0x059D, 0x059E, 0x059F, 0x05A0, 0x05A1,
      0x05A8, 0x05A9, 0x05AB, 0x05AC, 0x05AF, 0x05C4, 0x0610, 0x0611, 0x0612, 0x0613, 0x0614, 0x0615,
      0x0616, 0x0617, 0x0657, 0x0658, 0x0659, 0x065A, 0x065B, 0x065D, 0x065E, 0x06D6, 0x06D7, 0x06D8,
      0x06D9, 0x06DA, 0x06DB, 0x06DC, 0x06DF, 0x06E0, 0x06E1, 0x06E2, 0x06E4, 0x06E7, 0x06E8, 0x06EB,
      0x06EC, 0x0730, 0x0732, 0x0733, 0x0735, 0x0736, 0x073A, 0x073D, 0x073F, 0x0740, 0x0741, 0x0743,
      0x0745, 0x0747, 0x0749, 0x074A, 0x07EB, 0x07EC, 0x07ED, 0x07EE, 0x07EF, 0x07F0, 0x07F1, 0x07F3,
      0x0816, 0x0817, 0x0818, 0x0819, 0x081B, 0x081C, 0x081D, 0x081E, 0x081F, 0x0820, 0x0821, 0x0822,
      0x0823, 0x0825, 0x0826, 0x0827, 0x0829, 0x082A, 0x082B, 0x082C, 0x082D, 0x0951, 0x0953, 0x0954,
      0x0F82, 0x0F83, 0x0F86, 0x0F87, 0x135D, 0x135E, 0x135F, 0x17DD, 0x193A, 0x1A17, 0x1A75, 0x1A76,
      0x1A77, 0x1A78, 0x1A79, 0x1A7A, 0x1A7B, 0x1A7C, 0x1B6B, 0x1B6D, 0x1B6E, 0x1B6F, 0x1B70, 0x1B71,
      0x1B72, 0x1B73, 0x1CD0, 0x1CD1, 0x1CD2, 0x1CDA, 0x1CDB, 0x1CE0, 0x1DC0, 0x1DC1, 0x1DC3, 0x1DC4,
      0x1DC5, 0x1DC6, 0x1DC7, 0x1DC8, 0x1DC9, 0x1DCB, 0x1DCC, 0x1DD1, 0x1DD2, 0x1DD3, 0x1DD4, 0x1DD5,
      0x1DD6, 0x1DD7, 0x1DD8, 0x1DD9, 0x1DDA, 0x1DDB, 0x1DDC, 0x1DDD, 0x1DDE, 0x1DDF, 0x1DE0, 0x1DE1,
      0x1DE2, 0x1DE3, 0x1DE4, 0x1DE5, 0x1DE6, 0x1DFE, 0x20D0, 0x20D1, 0x20D4, 0x20D5, 0x20D6, 0x20D7,
      0x20DB, 0x20DC, 0x20E1, 0x20E7, 0x20E9, 0x20F0, 0x2CEF, 0x2CF0, 0x2CF1, 0x2DE0, 0x2DE1, 0x2DE2,
      0x2DE3, 0x2DE4, 0x2DE5, 0x2DE6, 0x2DE7, 0x2DE8, 0x2DE9, 0x2DEA, 0x2DEB, 0x2DEC, 0x2DED, 0x2DEE,
      0x2DEF, 0x2DF0, 0x2DF1, 0x2DF2, 0x2DF3, 0x2DF4, 0x2DF5, 0x2DF6, 0x2DF7, 0x2DF8, 0x2DF9, 0x2DFA,
      0x2DFB, 0x2DFC, 0x2DFD, 0x2DFE, 0x2DFF, 0xA66F, 0xA67C, 0xA67D, 0xA6F0, 0xA6F1, 0xA8E0, 0xA8E1,
      0xA8E2, 0xA8E3, 0xA8E4, 0xA8E5, 0xA8E6, 0xA8E7, 0xA8E8, 0xA8E9, 0xA8EA, 0xA8EB, 0xA8EC, 0xA8ED,
      0xA8EE, 0xA8EF, 0xA8F0, 0xA8F1, 0xAAB0, 0xAAB2, 0xAAB3, 0xAAB7, 0xAAB8, 0xAABE, 0xAABF, 0xAAC1,
      0xFE20, 0xFE21, 0xFE22, 0xFE23, 0xFE24, 0xFE25, 0xFE26, 0x10A0F, 0x10A38, 0x1D185, 0x1D186, 0x1D187,
      0x1D188, 0x1D189, 0x1D1AA, 0x1D1AB, 0x1D1AC, 0x1D1AD, 0x1D242, 0x1D243, 0x1D244,
    }

    private MARK_INDEX = begin
      index = {} of Char => Int32
      INDEX_MARKS.each_with_index { |mark, i| index[mark.unsafe_chr] = i }
      index
    end

    # :nodoc:
    # The images a terminal shows.
    class Graphics
      getter placements = [] of Placement
      getter inline = {} of UInt32 => InlineImage
      # Counts changes, for views to know when to draw the images again.
      getter generation = 0_u64
      @next_id = 0_u32

      def initialize(@colors : Colors, &@on_change : ->)
      end

      def changed : Nil
        @generation &+= 1
        @on_change.call
      end

      # Draws the indexed images in the terminal's colors again.
      def recolor : Nil
        seen = Set(UInt64).new
        each_image { |image| image.recolor(@colors) if image.indexes && seen.add?(image.object_id) }
      end

      def place(placement : Placement) : Nil
        @placements << placement
        placement.image.recolor(@colors)
        placement.image.hold(self)
        changed
      end

      def add_inline(image : Image, cols : Int32, rows : Int32, source : {Int32, Int32, Int32, Int32}) : InlineImage
        loop do
          @next_id = (@next_id &+ 1) & 0xffffff
          break unless @next_id == 0 || @inline.has_key?(@next_id)
        end
        made = InlineImage.new(self, @next_id, image, cols, rows, source)
        @inline[made.id] = made
        image.recolor(@colors)
        image.hold(self)
        changed
        made
      end

      # Removes the placements the block selects and those relative to them.
      def delete(& : Placement -> Bool) : Nil
        selected = @placements.select { |placement| yield placement }
        gone = [] of Image
        until selected.empty?
          @placements.reject! { |placement| selected.any?(&.same?(placement)) }
          selected.each do |placement|
            placement.drop
            gone << placement.image
          end
          selected = @placements.select { |placement| placement.parent.try { |image| selected.any?(&.same?(image)) } }
        end
        release(gone)
      end

      def delete_inline(image : InlineImage) : Nil
        return unless @inline[image.id]?.same?(image)
        @inline.delete(image.id)
        release([image.image])
      end

      # Removes every image.
      def clear : Nil
        gone = @placements.map(&.image).concat(@inline.each_value.map(&.image))
        @placements.each(&.drop)
        @placements.clear
        @inline.clear
        release(gone)
      end

      # Drops the placements whose rows left the history.
      def prune : Nil
        delete { |p| p.parent.nil? && p.index + p.rows <= p.list.first_shown }
      end

      # Moves the animations on to *now*; returns the milliseconds until the
      # next frame changes, nil when none plays.
      def animate(now : Float64) : Float64?
        wait = nil
        seen = [] of Image
        each_image do |image|
          next if seen.any?(&.same?(image))
          seen << image
          next unless left = image.advance(now)
          wait = wait ? Math.min(wait, left) : left
        end
        wait
      end

      private def release(images : Array(Image)) : Nil
        return if images.empty?
        images.each { |image| image.release(self) unless used?(image) }
        changed
      end

      private def used?(image : Image) : Bool
        each_image { |other| return true if other.same?(image) }
        false
      end

      private def each_image(& : Image ->) : Nil
        @placements.each { |p| yield p.image }
        @inline.each_value { |i| yield i.image }
      end
    end

    # :nodoc:
    getter graphics : Graphics { Graphics.new(colors) { touch } }

    # Returns the size of a cell in pixels, which images are measured in; the
    # host keeps it at its font's.
    getter cell_pixels : {Int32, Int32} = {8, 16}

    # Sets the size of a cell in pixels. Emits `Event::Resized` when it
    # changed.
    def cell_pixels=(size : {Int32, Int32}) : {Int32, Int32}
      size = {Math.max(size[0], 1), Math.max(size[1], 1)}
      return size if size == @cell_pixels
      @cell_pixels = size
      emit Event::Resized.new(cols, @height)
      size
    end

    # Returns the images placed on the screen in view and in its history.
    def placements : Array(Placement)
      list = shown_screen.list
      graphics.placements.select(&.list.same?(list))
    end

    # Returns how many images can be placed relative to each other in a chain.
    MAX_RELATIVE_DEPTH = 8

    # Shows *image* at the cursor, or at the cell *at* (column, row) without
    # moving the cursor, and returns the placement to move or remove it by.
    #
    # It covers *cols* x *rows* cells; one left out follows the other by the
    # image's shape, both its pixels. *source* shows only that part of the
    # image (x, y, width, height), *offset* moves it by pixels, *contain* keeps
    # its shape in its cells. *layer* puts it under or over the text, *z*
    # orders images within a layer. *cursor* says where the cursor goes,
    # scrolling at the bottom margin.
    #
    # ```
    # logo = term.place_image(image, cols: 20, layer: :below_text)
    # logo.remove
    # ```
    #
    # With *relative_to*, *at* counts from that image's cell instead and may be
    # negative: the image moves, scrolls and goes with the other one. The cursor
    # stays.
    #
    # ```
    # frame = term.place_image(border, cols: 22, rows: 12)
    # term.place_image(photo, cols: 20, rows: 10, relative_to: frame, at: {1, 1}, z: 1)
    # ```
    #
    # Raises `IndexError` when *at* is outside the screen, and `ArgumentError`
    # when *source* is empty, *relative_to* is gone or more than
    # `MAX_RELATIVE_DEPTH` images hang on each other.
    def place_image(image : Image, *, cols : Int32? = nil, rows : Int32? = nil, at : {Int32, Int32}? = nil,
                    relative_to : Placement? = nil, source : {Int32, Int32, Int32, Int32}? = nil,
                    offset : {Int32, Int32} = {0, 0}, layer : ImageLayer = ImageLayer::AboveText, z : Int32 = 0, contain : Bool = false,
                    cursor : ImageCursor = ImageCursor::After) : Placement
      source = crop_source(image, source)
      cols, rows = image_cells(source, cols, rows, offset)
      if relative_to
        raise ArgumentError.new("the image it is relative to is gone") unless graphics.placements.any?(&.same?(relative_to))
        raise ArgumentError.new("more than #{MAX_RELATIVE_DEPTH} relative images") if relative_to.depth >= MAX_RELATIVE_DEPTH
        placement = Placement.new(graphics, image, relative_to.list, {relative_to, *(at || {0, 0})}, cols, rows, source,
          offset, layer, z, contain)
        graphics.place(placement)
        return placement
      end
      screen = @screen
      x, y = at || {screen.cursor.x, screen.cursor.y}
      raise IndexError.new unless 0 <= x < screen.cols && 0 <= y < screen.rows
      placement = Placement.new(graphics, image, screen.list, screen.list.pin(x, y), cols, rows, source, offset, layer, z,
        contain)
      graphics.place(placement)
      move_past(x, cols, rows, cursor) unless at
      placement
    end

    # Removes the images the block selects from the screen in view and its
    # history.
    def remove_images(& : Placement -> Bool) : Nil
      list = shown_screen.list
      graphics.delete { |p| p.list.same?(list) && yield p }
    end

    # Removes every image, placed and inline, from every screen.
    def clear_images : Nil
      graphics.clear
    end

    # Returns *image* made to show in cells: `#write_image` writes the cells.
    # It fits in *cols* x *rows* cells, at most `InlineImage::MAX_CELLS` each,
    # keeping its shape; see `#place_image` for sizes left out and *source*.
    def inline_image(image : Image, *, cols : Int32? = nil, rows : Int32? = nil,
                     source : {Int32, Int32, Int32, Int32}? = nil) : InlineImage
      source = crop_source(image, source)
      cols, rows = image_cells(source, cols, rows, {0, 0})
      graphics.add_inline(image, Math.min(cols, InlineImage::MAX_CELLS), Math.min(rows, InlineImage::MAX_CELLS), source)
    end

    # Writes the cells of *image* at the cursor, its rows below each other
    # from the cursor's column on, cut at the right margin; *rows* and *cols*
    # write only that part. The cursor ends after the last row's cells.
    def write_image(image : InlineImage, *, rows : Range(Int32, Int32) = 0..(image.rows - 1),
                    cols : Range(Int32, Int32) = 0..(image.cols - 1)) : Nil
      screen = @screen
      x = screen.cursor.x
      right = screen.cursor.x <= screen.right ? screen.right : screen.cols - 1
      first_col, last_col = bounds(cols, image.cols)
      first_row, last_row = bounds(rows, image.rows)
      last_col = Math.min(last_col, first_col + right - x)
      return if first_col > last_col || first_row > last_row
      pen, link = screen.pen, screen.link
      screen.pen = Style.new(fg: TrueColor.pack((image.id >> 16) & 0xff, (image.id >> 8) & 0xff, image.id & 0xff),
        bg: pen.bg)
      screen.link = nil
      (first_row..last_row).each do |row|
        unless row == first_row
          screen.index
          move_absolute(x)
        end
        (first_col..last_col).each do |col|
          screen.print(PLACEHOLDER)
          screen.print(INDEX_MARKS[row].to_u32)
          screen.print(INDEX_MARKS[col].to_u32)
        end
      end
      screen.pen = pen
      screen.link = link
      touch
    end

    # :nodoc:
    # The row of the view *placement* starts on, which may be outside it, and
    # its column.
    def placement_cell(placement : Placement) : {Int32, Int32}
      {placement.index - view_top, placement.col}
    end

    # :nodoc:
    # Yields each run of cells of *ref* showing a row of an inline image:
    # column, length, image, its row and first column.
    def each_inline(ref : Ref, & : Int32, Int32, InlineImage, Int32, Int32 ->) : Nil
      return if graphics.inline.empty?
      run = nil
      ref.page.cols.times do |x|
        part = inline_cell(ref, x)
        if part && run && run[2].same?(part[0]) && run[3] == part[1] && run[4] + run[1] == part[2]
          run = {run[0], run[1] + 1, run[2], run[3], run[4]}
          next
        end
        yield *run if run
        run = part ? {x, 1, part[0], part[1], part[2]} : nil
      end
      yield *run if run
    end

    # :nodoc:
    # Whether *rune* stands for a part of an inline image.
    def self.placeholder?(rune : UInt32) : Bool
      rune == PLACEHOLDER
    end

    # The inline image, row and column cell *x* of *ref* shows.
    private def inline_cell(ref : Ref, x : Int32) : {InlineImage, Int32, Int32}?
      packed = ref[x]
      return unless packed.rune == PLACEHOLDER
      color = ref.page.styles[packed.style].fg
      return unless TrueColor.true?(color)
      return unless image = graphics.inline[color & 0xffffff]?
      return unless cluster = ref.page.cluster(ref.row, x)
      marks = Char::Reader.new(cluster)
      return unless row = MARK_INDEX[marks.next_char]?
      return unless col = MARK_INDEX[marks.next_char]?
      {image, row, col}
    end

    private def bounds(range : Range(Int32, Int32), size : Int32) : {Int32, Int32}
      last = range.exclusive? ? range.end - 1 : range.end
      {Math.max(range.begin, 0), Math.min(last, size - 1)}
    end

    private def crop_source(image : Image, source : {Int32, Int32, Int32, Int32}?) : {Int32, Int32, Int32, Int32}
      return {0, 0, image.width, image.height} unless source
      x = source[0].clamp(0, image.width)
      y = source[1].clamp(0, image.height)
      w = Math.min(source[2], image.width - x)
      h = Math.min(source[3], image.height - y)
      raise ArgumentError.new("the source rectangle is empty") if w <= 0 || h <= 0
      {x, y, w, h}
    end

    # The cells *source* of an image takes.
    private def image_cells(source : {Int32, Int32, Int32, Int32}, cols : Int32?, rows : Int32?,
                            offset : {Int32, Int32}) : {Int32, Int32}
      cw, ch = @cell_pixels
      w, h = source[2], source[3]
      if cols && rows
        {Math.max(cols, 1), Math.max(rows, 1)}
      elsif cols
        cols = Math.max(cols, 1)
        {cols, Math.max((cols.to_f * cw * h / (w.to_f * ch)).round.to_i, 1)}
      elsif rows
        rows = Math.max(rows, 1)
        {Math.max((rows.to_f * ch * w / (h.to_f * cw)).round.to_i, 1), rows}
      else
        {Math.max((w + offset[0] + cw - 1) // cw, 1), Math.max((h + offset[1] + ch - 1) // ch, 1)}
      end
    end

    private def move_past(x : Int32, cols : Int32, rows : Int32, cursor : ImageCursor) : Nil
      case cursor
      in .stay?
      in .after?
        (rows - 1).times { @screen.index }
        @screen.forward(cols)
      in .below?
        rows.times { @screen.index }
        move_absolute(x)
      end
    end

    # Moves the cursor to column *x* of the screen, whatever `Mode::Origin`
    # says.
    private def move_absolute(x : Int32) : Nil
      @screen.column_to(x - (@modes[Mode::Origin] ? @screen.left : 0))
    end
  end
end
