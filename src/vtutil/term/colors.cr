module VTUtil
  class Terminal
    # Holds the colors a terminal changed from its theme's: the palette, the
    # default colors, the cursor's, its text's, the selection's, the mouse pointer's and
    # those that stand for attributes. Text
    # already written in a changed color changes with it.
    #
    # ```
    # term.colors[1] = "#ff5555"
    # term.colors.background = "navy"
    # term.colors.reset
    # ```
    #
    # Colors are `Color`s with an RGB value, color names or `#rrggbb` strings,
    # or palette indices standing for what they show now; nil takes the theme's
    # back.
    class Colors
      # Returns the number of slots `#push` saves in.
      MAX_SAVED = 10

      # The index after the last extra color of `Palette`.
      private EXTRA_END = Palette::CURSOR + Palette::EXTRA_COLORS.size

      @set = {} of UInt32 => Palette::RGB
      @defaults = {} of UInt32 => Palette::RGB
      @saved = Array(Hash(UInt32, Palette::RGB)?).new(MAX_SAVED, nil)
      # The colors made to take theirs from the text.
      @dynamic = Set(UInt32).new

      # Returns the slot `#push` saved in last and `#pop` did not empty, 0
      # when there is none.
      getter saved_top = 0

      # :nodoc:
      def initialize(&@on_change : ->)
      end

      # Returns palette color *index* (0-255) as it shows.
      def [](index : Int32) : Palette::RGB
        rgb(palette(index))
      end

      # Returns color *index* of `Palette` as it shows: 0-255 the palette,
      # `Palette::CURSOR` to `Palette::POINTER_BACKGROUND` the extra colors.
      def [](index : UInt32) : Palette::RGB
        rgb(extra(index))
      end

      # Sets palette color *index* (0-255).
      def []=(index : Int32, color : Color | Palette::RGB | String | Int32 | Nil)
        put(palette(index), color)
      end

      # Sets color *index* of `Palette`, an extra color too; nil takes the
      # theme's back.
      def []=(index : UInt32, color : Color | Palette::RGB | String | Int32 | Nil)
        put(extra(index), color)
      end

      {% for name, index in {
                              "foreground"  => "FOREGROUND",
                              "background"  => "BACKGROUND",
                              "cursor"      => "CURSOR",
                              "cursor_text" => "REVERSE_CURSOR",
                            } %}
        # Returns the {{ name.id }} color as it shows.
        def {{ name.id }} : Palette::RGB
          rgb(Palette::{{ index.id }})
        end

        # Sets the {{ name.id }} color.
        def {{ name.id }}=(color : Color | String | Int32 | Nil)
          put(Palette::{{ index.id }}, color)
        end
      {% end %}

      {% for name in %w[bold underline blink reverse italic] %}
        # Returns the color {{ name.id }} text in the default foreground shows
        # in, nil when it has none of its own.
        def {{ name.id }} : Palette::RGB?
          @set[Palette::SPECIAL_{{ name.upcase.id }}]?
        end

        # Sets the color {{ name.id }} text in the default foreground shows in.
        def {{ name.id }}=(color : Color | String | Int32 | Nil)
          put(Palette::SPECIAL_{{ name.upcase.id }}, color)
        end
      {% end %}

      {% for name in %w[foreground background] %}
        # Returns the {{ name.id }} of the mouse pointer, nil for its theme's.
        def pointer_{{ name.id }} : Palette::RGB?
          @set[Palette::POINTER_{{ name.upcase.id }}]?
        end

        # Sets the {{ name.id }} of the mouse pointer: the foreground is its
        # body, the background its outline.
        def pointer_{{ name.id }}=(color : Color | String | Int32 | Nil)
          put(Palette::POINTER_{{ name.upcase.id }}, color)
        end
      {% end %}

      {% for name in %w[foreground background] %}
        # Returns the {{ name.id }} of selected text, nil while it shows with
        # its colors swapped.
        def selection_{{ name.id }} : Palette::RGB?
          @set[Palette::SELECTION_{{ name.upcase.id }}]?
        end

        # Sets the {{ name.id }} of selected text; with only one of the two
        # set, the other stays the text's own.
        def selection_{{ name.id }}=(color : Color | String | Int32 | Nil)
          put(Palette::SELECTION_{{ name.upcase.id }}, color)
        end
      {% end %}

      # Returns the color a visual bell flashes in, nil to show the view in
      # reverse video.
      def visual_bell : Palette::RGB?
        @set[Palette::VISUAL_BELL]?
      end

      # Sets the color a visual bell flashes in.
      def visual_bell=(color : Color | String | Int32 | Nil)
        put(Palette::VISUAL_BELL, color)
      end

      # Makes color *index* of `Palette` take its color from the text, until
      # it is set or reset: the cursor (`Palette::CURSOR`) that of the text
      # under it, the cursor's text (`Palette::REVERSE_CURSOR`) that text's
      # background, selections and visual bells show in reverse video. Raises
      # `ArgumentError` for other colors.
      def dynamic(index : UInt32) : Nil
        unless index.in?(Palette::CURSOR, Palette::REVERSE_CURSOR, Palette::SELECTION_BACKGROUND,
                 Palette::SELECTION_FOREGROUND, Palette::VISUAL_BELL)
          raise ArgumentError.new("color #{index} cannot be dynamic")
        end
        @set.delete(index)
        return unless @dynamic.add?(index)
        @on_change.call
      end

      # Returns whether color *index* takes its color from the text
      # (`#dynamic`).
      def dynamic?(index : UInt32) : Bool
        @dynamic.includes?(index)
      end

      # Takes every color back to the theme's.
      def reset : Nil
        return if @set.empty? && @dynamic.empty?
        @set.clear
        @dynamic.clear
        @on_change.call
      end

      # Saves the colors in slot *slot* (1-`MAX_SAVED`), by default the one
      # above `#saved_top`; nothing outside that range (XTPUSHCOLORS).
      def push(slot : Int32 = @saved_top + 1) : Nil
        return unless 1 <= slot <= MAX_SAVED
        @saved[slot - 1] = @set.dup
        @saved_top = slot
      end

      # Takes back the colors of slot *slot*, by default `#saved_top`, and
      # empties it; nothing when it is empty (XTPOPCOLORS).
      def pop(slot : Int32 = @saved_top) : Nil
        return unless 1 <= slot <= MAX_SAVED
        return unless set = @saved[slot - 1]
        @saved[slot - 1] = nil
        @saved_top = slot - 1 if slot == @saved_top
        return if set == @set
        @set = set
        @on_change.call
      end

      # Returns how many slots hold colors `#push` saved.
      def saved_count : Int32
        @saved.count(&.itself)
      end

      # :nodoc:
      def changed?(index : UInt32) : Palette::RGB?
        @set[index]?
      end

      # :nodoc:
      # Sets what color *index* is while unchanged.
      def set_default(index : UInt32, rgb : Palette::RGB) : Nil
        @defaults[index] = rgb
      end

      # :nodoc:
      def clear : Nil
        @saved.fill(nil)
        @saved_top = 0
        reset
      end

      private def palette(index : Int32) : UInt32
        raise IndexError.new("palette index #{index} not in 0-255") unless 0 <= index <= 255
        index.to_u32
      end

      private def extra(index : UInt32) : UInt32
        raise IndexError.new("color index #{index} not in 0-#{EXTRA_END - 1}") unless index < EXTRA_END
        index
      end

      private def rgb(index : UInt32) : Palette::RGB
        @set[index]? || @defaults[index]? || case index
        when 0...16              then Palette.parse(Palette::COLORS[index]) || {0_u8, 0_u8, 0_u8}
        when 16...256            then Palette.cube(index.to_i)
        when Palette::BACKGROUND then {0_u8, 0_u8, 0_u8}
        else                          {0xe5_u8, 0xe5_u8, 0xe5_u8}
        end
      end

      private def put(index : UInt32, color : Color | Palette::RGB | String | Int32 | Nil) : Nil
        if @dynamic.delete(index)
          @set.delete(index)
          @set[index] = resolve(color) if color
          return @on_change.call
        end
        if color.nil?
          return unless @set.delete(index)
        else
          value = resolve(color)
          return if @set[index]? == value
          @set[index] = value
        end
        @on_change.call
      end

      private def resolve(color : Color | Palette::RGB | String | Int32) : Palette::RGB
        return color if color.is_a?(Palette::RGB)
        return self[color] if color.is_a?(Int32)
        color = Color.parse(color) if color.is_a?(String)
        return Palette.unpack(color.value & 0xffffff) if color.true?
        rgb(color.value)
      end
    end

    # Returns the colors changed from the theme's.
    getter colors : Colors do
      Colors.new do
        @graphics.try &.recolor
        damage
        emit Event::ColorsChanged.new
      end
    end
  end
end
