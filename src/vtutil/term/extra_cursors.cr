module VTUtil
  class Terminal
    @extra_cursors = {} of {Int32, Int32} => CursorStyle

    # Returns the color of the extra cursors, nil for the cursor's.
    getter extra_cursor_color : Color? = nil

    # Returns the color of the text under extra block cursors, nil for the
    # background's.
    getter extra_cursor_text_color : Color? = nil

    # Sets the color of the extra cursors, nil for the cursor's.
    def extra_cursor_color=(color : Color | String | Int32 | Nil)
      @extra_cursor_color = color.try { |c| Pen.color(c) }
      damage
    end

    # Sets the color of the text under extra block cursors, nil for the
    # background's.
    def extra_cursor_text_color=(color : Color | String | Int32 | Nil)
      @extra_cursor_text_color = color.try { |c| Pen.color(c) }
      damage
    end

    # Shows a further cursor at column *x*, row *y* in *style*, `Default` the
    # style of the cursor (kitty multiple cursors). Extra cursors stay at
    # their cells when the text scrolls and go when the terminal resizes or
    # changes between the main and the alternate screen.
    #
    # Raises `IndexError` outside the screen.
    def add_cursor(x : Int32, y : Int32, style : CursorStyle = CursorStyle::Default) : Nil
      raise IndexError.new unless 0 <= x < cols && 0 <= y < rows
      @extra_cursors[{x, y}] = style
      dirty_row(y)
    end

    # Removes the extra cursor at column *x*, row *y*.
    def remove_cursor(x : Int32, y : Int32) : Nil
      dirty_row(y) if @extra_cursors.delete({x, y})
    end

    # Removes the extra cursors.
    def clear_cursors : Nil
      return if @extra_cursors.empty?
      @extra_cursors.clear
      damage
    end

    # Returns the extra cursors: column, row and style.
    def extra_cursors : Array({Int32, Int32, CursorStyle})
      @extra_cursors.map { |(x, y), style| {x, y, style} }
    end

    private def dirty_row(y : Int32) : Nil
      ref = main.ref(y)
      ref.page.dirty(ref.row)
      touch
    end
  end
end
