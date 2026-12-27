require "uri"

module VTUtil
  class Terminal
    # Returns the command line of the last command, nil when none was given
    # (`#mark_output`).
    getter command_line : String? = nil

    # Returns whether the shell draws its prompt again after a resize (OSC 133
    # A without `redraw=0`): `#resize` then blanks the prompt the cursor is in,
    # down to the bottom, rather than rewrapping it.
    property? redraws_prompt = false

    # Marks the cursor's row as the start of a prompt (OSC 133 A), which
    # `#scroll_to_prompt` finds; *continuation* marks a further row of it.
    # Emits `Event::Prompt` for a new prompt.
    def mark_prompt(*, continuation : Bool = false) : Nil
      @screen.mark(continuation ? RowFlags::SecondaryPrompt : RowFlags::Prompt)
      touch
      return if continuation
      close_command
      @command_line = nil
      emit Event::Prompt.new
    end

    # Marks the cursor's row as the start of the output of *command_line*
    # (OSC 133 C). Emits `Event::CommandStarted`.
    def mark_output(command_line : String? = nil) : Nil
      @screen.mark(RowFlags::Output)
      @command_line = command_line if command_line
      open_command
      touch
      emit Event::CommandStarted.new(@command_line)
    end

    # Marks the cursor as the end of a command's output (OSC 133 D) that
    # ended with *exit_code*; the prompt of one that failed is marked so.
    # *command_line* is the command's, when `#mark_output` did not get it.
    # Emits `Event::CommandFinished`.
    def mark_command_finished(exit_code : Int32? = nil, command_line : String? = nil) : Nil
      @command_line = command_line if command_line
      @screen.mark_failed if exit_code && exit_code != 0
      close_command(exit_code)
      touch
      emit Event::CommandFinished.new(exit_code, @command_line)
    end

    # Blanks the rows from the top of the prompt the cursor is in to the
    # bottom of the first page, for a shell that draws it again.
    private def blank_prompt : Nil
      return unless @redraws_prompt && !alternate_screen? && @page == 0
      screen = @pages[0]
      screen.cursor.y.downto(0) do |y|
        flags = screen.list[y].flags
        return if flags.output?
        next unless flags.prompt? || flags.secondary_prompt?
        (y...screen.rows).each { |row| screen.clear_row(row) }
        return touch
      end
    end

    # Marks the cursor's row for `#scroll_to_mark` (OSC 1337 SetMark).
    def set_mark : Nil
      @screen.mark(RowFlags::Mark)
      touch
    end

    # Scrolls the view to the *delta*th prompt below its top, above it when
    # negative; returns whether there is one.
    def scroll_to_prompt(delta : Int32) : Bool
      scroll_to_row(delta, &.prompt?)
    end

    # Scrolls the view to the *delta*th mark below its top, above it when
    # negative; returns whether there is one.
    def scroll_to_mark(delta : Int32) : Bool
      scroll_to_row(delta, &.mark?)
    end

    private def scroll_to_row(delta : Int32, & : RowFlags -> Bool) : Bool
      return false if delta == 0
      list = shown_screen.list
      ref = list.at(view_top)
      left = delta.abs
      while ref = list.offset(ref, delta.sign)
        next unless yield ref.flags
        left -= 1
        next unless left == 0
        scroll_view(view_top - list.index(ref))
        return true
      end
      false
    end
  end
end
