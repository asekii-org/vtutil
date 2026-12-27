module VTUtil
  class Terminal
    # Keeps images by id and their placements by placement id
    # (`Terminal#image_store`), as kitty graphics names them. Placing an image
    # again with the same nonzero placement id moves it; storing another image
    # under an id removes everything that showed the old one.
    #
    # ```
    # term.image_store.store(1, Image.read("logo.png"))
    # term.image_store.place(1, 2, cols: 10)
    # term.image_store.placement?(1, 2) # => the placement
    # ```
    class ImageStore
      # An image placed by id without cells of its own (kitty's virtual
      # placements): the cells `Terminal#write_image` writes from `#inline`
      # show its parts.
      class Virtual
        getter image_id : UInt32
        getter id : UInt32
        getter image : Image
        getter cols : Int32
        getter rows : Int32
        # Returns the part of the image it shows: x, y, width and height.
        getter source : {Int32, Int32, Int32, Int32}
        @inline : InlineImage? = nil

        # :nodoc:
        def initialize(@terminal : Terminal, @image_id, @id, @image, @cols, @rows, @source)
        end

        # Returns the image made to show in cells, made again after the
        # terminal removed it.
        def inline : InlineImage
          made = @inline
          return made if made && @terminal.graphics.inline[made.id]?.same?(made)
          @inline = @terminal.inline_image(@image, cols: @cols, rows: @rows, source: @source)
        end

        # :nodoc:
        def showing?(id : UInt32) : Bool
          @inline.try(&.id) == id
        end

        # :nodoc:
        def drop : Nil
          @inline.try(&.remove)
          @inline = nil
        end
      end

      private record Entry, image : Image, number : UInt32
      private record Named, image_id : UInt32, id : UInt32, placement : Placement

      @images = {} of UInt32 => Entry
      @placements = [] of Named
      @virtual = [] of Virtual

      # :nodoc:
      def initialize(@terminal : Terminal)
      end

      # Returns the image kept as *id*, nil when there is none.
      def []?(id : UInt32) : Image?
        @images[id]?.try(&.image)
      end

      # Returns whether an image is kept as *id*.
      def includes?(id : UInt32) : Bool
        @images.has_key?(id)
      end

      # Returns the id of the image stored last with *number*, nil when there
      # is none.
      def id_for_number?(number : UInt32) : UInt32?
        found = nil
        @images.each { |id, entry| found = id if entry.number == number }
        found
      end

      # Keeps *image* as *id*, with *number* to find it by
      # (`#id_for_number?`); the image kept as *id* before goes with
      # everything that showed it.
      def store(id : UInt32, image : Image, number : UInt32 = 0) : Nil
        delete(id)
        @images[id] = Entry.new(image, number)
      end

      # Places the image kept as *image_id* as `Terminal#place_image` does
      # with *options*, and names the placement *id*; a nonzero *id* first
      # removes the placement it named before.
      #
      # Raises `KeyError` when no image is kept as *image_id*, otherwise as
      # `Terminal#place_image`.
      def place(image_id : UInt32, id : UInt32 = 0_u32, **options) : Placement
        image = self[image_id]? || raise KeyError.new("no image #{image_id}")
        remove_placement(image_id, id) if id != 0
        placement = @terminal.place_image(image, **options)
        @placements << Named.new(image_id, id, placement)
        placement
      end

      # :nodoc:
      # Yields each image kept, with its id and number.
      def each_image(& : UInt32, Image, UInt32 ->) : Nil
        @images.each { |id, entry| yield id, entry.image, entry.number }
      end

      # :nodoc:
      # The virtual placement whose cells show inline image *id*.
      def virtual_showing?(id : UInt32) : Virtual?
        @virtual.find { |virtual| virtual.showing?(id) }
      end

      # :nodoc:
      def each_virtual(& : Virtual ->) : Nil
        @virtual.each { |virtual| yield virtual }
      end

      # Returns the placement *id* of the image kept as *image_id*, nil when
      # it is gone.
      def placement?(image_id : UInt32, id : UInt32) : Placement?
        prune
        @placements.find { |named| named.image_id == image_id && named.id == id }.try(&.placement)
      end

      # Returns the image id and the placement id *placement* was placed with,
      # nil for one `#place` did not place.
      def name_of?(placement : Placement) : {UInt32, UInt32}?
        @placements.find(&.placement.same?(placement)).try { |named| {named.image_id, named.id} }
      end

      # Places the image kept as *image_id* virtually as *id*: *cols* x *rows*
      # cells showing its *source*. Replaces the virtual placement *id* had.
      #
      # Raises `KeyError` when no image is kept as *image_id*.
      def place_virtual(image_id : UInt32, id : UInt32, cols : Int32, rows : Int32,
                        source : {Int32, Int32, Int32, Int32}) : Virtual
        image = self[image_id]? || raise KeyError.new("no image #{image_id}")
        @virtual.reject! do |other|
          next false unless other.image_id == image_id && other.id == id
          other.drop
          true
        end
        virtual = Virtual.new(@terminal, image_id, id, image, cols, rows, source)
        @virtual << virtual
        virtual
      end

      # Returns the virtual placement *id* of the image kept as *image_id*;
      # for *id* 0 without one, the image's first. Nil when there is none.
      def virtual?(image_id : UInt32, id : UInt32) : Virtual?
        found = nil
        @virtual.each do |virtual|
          next unless virtual.image_id == image_id
          return virtual if virtual.id == id
          found ||= virtual if id == 0
        end
        found
      end

      # Removes the placements, on every screen, and the virtual placements
      # the block selects by image id and placement id. Returns the ids of the
      # images they showed.
      def remove(& : UInt32, UInt32 -> Bool) : Array(UInt32)
        touched = [] of UInt32
        @placements.reject! do |named|
          next false unless yield named.image_id, named.id
          named.placement.remove
          touched << named.image_id
          true
        end
        @virtual.reject! do |virtual|
          next false unless yield virtual.image_id, virtual.id
          virtual.drop
          touched << virtual.image_id
          true
        end
        touched.uniq!
      end

      # Forgets the image kept as *id* when nothing shows it anymore.
      def release(id : UInt32) : Nil
        prune
        return if @placements.any?(&.image_id.==(id)) || @virtual.any?(&.image_id.==(id))
        @images.delete(id)
      end

      # Forgets the image kept as *id* and removes everything that shows it.
      def delete(id : UInt32) : Nil
        remove { |image_id, _| image_id == id }
        @images.delete(id)
      end

      # Forgets every image and removes everything that shows them.
      def clear : Nil
        @placements.each(&.placement.remove)
        @virtual.each(&.drop)
        @placements.clear
        @virtual.clear
        @images.clear
      end

      private def remove_placement(image_id : UInt32, id : UInt32) : Nil
        @placements.reject! do |named|
          next false unless named.image_id == image_id && named.id == id
          named.placement.remove
          true
        end
      end

      # Drops the placements the terminal removed.
      private def prune : Nil
        @placements.select!(&.placement.placed?)
      end
    end

    # Returns the images kept by id, for protocols that name them.
    getter image_store : ImageStore { ImageStore.new(self) }
  end
end
