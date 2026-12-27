module VTUtil
  class Terminal
    # Scrolls a rectangle of the screen by pixels
    # (`Terminal#smooth_region`): its lines, rows or columns, move as far as
    # whole cells and the rest is drawn between them.
    #
    # It keeps the lines that leave it, to show at its edge and when it scrolls
    # back; a line that comes in without one kept is blank, for the program to
    # write. Writing, scrolling or erasing inside it drops what it kept.
    class SmoothRegion
      getter x : Int32
      getter y : Int32
      getter width : Int32
      getter height : Int32
      # Returns whether it scrolls up and down, not sideways.
      getter? vertical : Bool
      # Returns how many lines it keeps past each edge.
      getter capacity : Int32
      # Returns whether rows leaving its top go to the history.
      getter? scrollback : Bool
      # Returns the id it was made with, 0 for none.
      getter id : Int32
      # Returns the pixels its cells are drawn moved by, past whole cells:
      # positive up or left.
      getter offset = 0
      # :nodoc:
      property total = 0_i64
      # :nodoc:
      property steps = 0_i64
      # :nodoc:
      # How many rows it put into the history.
      property pushed = 0
      # :nodoc:
      getter before = [] of Page
      # :nodoc:
      getter after = [] of Page

      # :nodoc:
      def initialize(@terminal : Terminal, @x, @y, @width, @height, @vertical, @capacity, @scrollback, @id)
      end

      # :nodoc:
      def offset=(offset : Int32) : Int32
        @offset = offset
      end

      # Returns how many lines it keeps past its near edge (top or left),
      # those in the history for one with `#scrollback?`.
      def kept_before : Int32
        @scrollback ? Math.min(@pushed, @terminal.history_size) : @before.size
      end

      # Returns how many lines it keeps past its far edge (bottom or right).
      def kept_after : Int32
        @after.size
      end

      # Returns the pixels it is scrolled by in all.
      def position : Int64
        @terminal.sync_smooth
        @total
      end

      # Scrolls by *pixels*: up or left when positive. Returns the number of
      # lines that came in at the far edge, negative at the near one; the
      # program writes those it had not shown before.
      def scroll_by(pixels : Int32) : Int32
        scroll_to(position + pixels)
      end

      # Scrolls to *position* pixels from where the region began (see
      # `#scroll_by`).
      def scroll_to(position : Int64 | Int32) : Int32
        @terminal.smooth_scroll(self, position.to_i64)
      end

      # Returns whether the region still scrolls: until it is removed, the
      # terminal resizes or another screen shows.
      def active? : Bool
        @terminal.smooth_regions.any?(&.same?(self))
      end

      # Ends the region; its cells stay where they are.
      def remove : Nil
        @terminal.remove_smooth(self)
      end

      # :nodoc:
      def lines : Int32
        @vertical ? @height : @width
      end

      # :nodoc:
      def discard : Nil
        @before.clear
        @after.clear
        @pushed = 0
        @offset = 0
      end

      # :nodoc:
      def touches?(top : Int32, bottom : Int32, left : Int32, right : Int32) : Bool
        top < @y + @height && bottom >= @y && left < @x + @width && right >= @x
      end

      # :nodoc:
      # The line in the gap its offset uncovers; *history* is the newest row
      # of the history.
      def edge(history : Ref?) : Ref?
        if @offset > 0
          return history if @scrollback && @pushed > 0
          @before.last?.try { |page| Ref.new(page, 0) }
        elsif @offset < 0
          @after.last?.try { |page| Ref.new(page, 0) }
        end
      end
    end

    # Returns the most smooth regions at a time.
    MAX_SMOOTH_REGIONS = 4

    @smooth = [] of SmoothRegion
    # The screen and cell size the regions are for.
    @smooth_screen : Screen? = nil
    @smooth_cell = {0, 0}

    # Makes the *width* x *height* cells at column *x*, row *y* scroll by
    # pixels, up and down or, unless *vertical*, sideways; a size left out
    # reaches the screen's edge.
    #
    # The region keeps *capacity* lines past each edge. With *scrollback* rows
    # leaving its top go to the history; it must then be vertical, start at the
    # top left of the main screen and be as wide. An *id* above 0 names it for
    # `#smooth_region?`, and first removes the region that had it.
    #
    # ```
    # region = term.smooth_region(0, 2, height: 10)
    # if region.scroll_by(5) > 0
    #   term.move_to(0, 11)
    #   term.write(next_line)
    # end
    # ```
    #
    # Raises `ArgumentError` when the cells are not on the screen, overlap
    # another region, *scrollback* is not possible or there are
    # `MAX_SMOOTH_REGIONS` already.
    def smooth_region(x : Int32 = 0, y : Int32 = 0, *, width : Int32? = nil, height : Int32? = nil,
                      vertical : Bool = true, capacity : Int32 = 1, scrollback : Bool = false,
                      id : Int32 = 0) : SmoothRegion
      sync_smooth
      smooth_region?(id).try(&.remove)
      screen = main
      width ||= screen.cols - x
      height ||= screen.rows - y
      unless x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= screen.cols && y + height <= screen.rows
        raise ArgumentError.new("the region is not on the screen")
      end
      if scrollback && !(vertical && x == 0 && y == 0 && width == screen.cols && screen.list.history_limit > 0)
        raise ArgumentError.new("the region cannot scroll into the history")
      end
      raise ArgumentError.new("more than #{MAX_SMOOTH_REGIONS} smooth regions") if @smooth.size >= MAX_SMOOTH_REGIONS
      if @smooth.any?(&.touches?(y, y + height - 1, x, x + width - 1))
        raise ArgumentError.new("the region overlaps another")
      end
      region = SmoothRegion.new(self, x, y, width, height, vertical, capacity.clamp(1, vertical ? height : width),
        scrollback, id)
      @smooth << region
      @smooth_screen = screen
      @smooth_cell = @cell_pixels
      screen.smooth_edits ||= SmoothEdits.new
      damage
      region
    end

    # Returns the regions that scroll.
    def smooth_regions : Array(SmoothRegion)
      sync_smooth
      @smooth.dup
    end

    # Returns the region made with *id*, nil when there is none or it no
    # longer scrolls.
    def smooth_region?(id : Int32) : SmoothRegion?
      return if id <= 0
      sync_smooth
      @smooth.find { |region| region.id == id }
    end

    # :nodoc:
    # The newest row of the history, for a region's edge.
    def smooth_history_edge : Ref?
      list = main.list
      list.offset(list[0], -1) if list.history > 0
    end

    # :nodoc:
    # Scrolls *region* to *target* pixels; returns the lines that came in.
    def smooth_scroll(region : SmoothRegion, target : Int64) : Int32
      sync_smooth
      return 0 unless @smooth.any?(&.same?(region))
      size = (region.vertical? ? @cell_pixels[1] : @cell_pixels[0]).to_i64
      up = -((-target) // size)
      down = target // size
      steps = if target > region.total
                up
              elsif target < region.total
                down
              else
                return 0
              end
      n = steps - region.steps
      region.steps = steps
      region.offset = (steps * size - target).to_i
      region.total = target
      smooth_move(region, n)
      damage
      n.clamp(-region.lines, region.lines).to_i
    end

    # :nodoc:
    def remove_smooth(region : SmoothRegion) : Nil
      return unless @smooth.reject! { |other| other.same?(region) }
      smooth_detach if @smooth.empty?
      damage
    end

    # :nodoc:
    # Drops what the regions kept where the text under them changed.
    def sync_smooth : Nil
      return if @smooth.empty?
      screen = @smooth_screen
      return smooth_clear if screen.nil? || !screen.same?(main) || @smooth_cell != @cell_pixels
      edits = screen.smooth_edits || return
      return if edits.empty?
      @smooth.each { |region| smooth_edited(region, edits) }
      edits.clear
    end

    private def smooth_edited(region : SmoothRegion, edits : SmoothEdits) : Nil
      return region.discard if edits.wiped?
      if edits.pushed > 0
        return region.discard unless region.scrollback?
        region.total += @cell_pixels[1].to_i64 * edits.pushed
        region.steps += edits.pushed
        region.pushed += edits.pushed
        region.after.clear
        region.offset = 0 if region.offset < 0
      end
      if edits.spans.any? { |span| region.touches?(*span) } ||
         (!region.vertical? && edits.rows.any? { |y| region.y <= y < region.y + region.height })
        region.discard
      end
    end

    # Moves the lines of *region* *n* cells on, keeping those that leave and
    # bringing back those kept.
    private def smooth_move(region : SmoothRegion, n : Int64) : Nil
      return if n == 0
      screen = main
      forward = n > 0
      kept = region.scrollback? && !forward ? region.pushed : (forward ? region.after : region.before).size
      x, y, w, h, v = region.x, region.y, region.width, region.height, region.vertical?
      first = v ? y : x
      last = first + region.lines - 1
      Math.min(n.abs, (region.lines + kept + region.capacity).to_i64).to_i.times do
        if forward
          if region.scrollback?
            incoming = region.after.pop?
            screen.push_history(h)
            region.pushed += 1
          else
            smooth_keep(region.before, screen.save_line(v, x, y, w, h, first), region.capacity)
            incoming = region.after.pop?
            screen.shift_line(v, x, y, w, h, true)
          end
          screen.load_line(v, x, y, w, h, last, incoming)
        else
          smooth_keep(region.after, screen.save_line(v, x, y, w, h, last), region.capacity)
          if region.scrollback? && region.pushed > 0
            region.pushed -= 1
            next if screen.pull_history(h)
            region.pushed = 0
          end
          incoming = region.before.pop?
          screen.shift_line(v, x, y, w, h, false)
          screen.load_line(v, x, y, w, h, first, incoming)
        end
      end
    end

    private def smooth_keep(side : Array(Page), line : Page, capacity : Int32) : Nil
      side << line
      side.shift if side.size > capacity
    end

    private def smooth_clear : Nil
      return if @smooth.empty?
      @smooth.clear
      smooth_detach
      damage
    end

    private def smooth_detach : Nil
      @smooth_screen.try &.smooth_edits = nil
      @smooth_screen = nil
    end
  end
end
