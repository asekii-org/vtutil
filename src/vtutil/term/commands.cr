module VTUtil
  class Terminal
    # Returns what is known of a command and where it is, as `Terminal#commands`
    # found it.
    #
    # Rows count as in `Terminal#row_text`: 0 is the top of the screen, negative
    # rows are history. They hold until the terminal scrolls or is resized; the
    # methods that take a command find it by its `#id`, wherever it is by then.
    struct Command
      # Returns the number of the command: later ones have higher numbers.
      getter id : Int64
      # Returns the command line, nil when the shell did not tell it.
      getter command_line : String?
      # Returns the exit code, nil while the command runs and when the shell did not tell it.
      getter exit_code : Int32?
      getter? running : Bool
      # Returns the rows from the prompt to the end of the output; without a prompt, those of the output.
      getter rows : Range(Int32, Int32)
      # Returns the rows of the output, an empty range when there is none.
      getter output_rows : Range(Int32, Int32)

      # :nodoc:
      def initialize(@id, @command_line, @exit_code, @running, @rows, @output_rows)
      end

      # Returns whether the command ended with an exit code other than 0.
      def failed? : Bool
        code = @exit_code
        !code.nil? && code != 0
      end
    end

    # The command whose output is being written.
    @running_command : CommandMark? = nil
    @last_command_id = 0_i64

    # Returns the commands whose output starts on the screen or in the history
    # (`#mark_output`), the oldest first. A command goes with the row its
    # output starts on.
    #
    # ```
    # if failed = term.commands.reverse_each.find(&.failed?)
    #   term.scroll_to_command(failed)
    # end
    # ```
    #
    # While the alternate screen is in use, these are still the commands of the
    # screen below it.
    def commands : Array(Command)
      screen = @pages[@page]
      found = [] of Command
      each_command(screen.list) { |index, ref, mark| found << command_of(screen, index, ref, mark) }
      found
    end

    # Returns the command whose prompt or output is on row *y*, which counts as
    # in `#row_text`; nil when there is none. On a row two commands share, it is
    # the later one.
    def command_at(y : Int32) : Command?
      commands.reverse_each.find(&.rows.includes?(y))
    end

    # Returns what *command* printed so far, wrapped rows joined; nil when it is no
    # longer in the history.
    def command_output(command : Command) : String?
      screen = @pages[@page]
      each_command(screen.list) do |index, ref, mark|
        return output_text(screen, index, ref, mark) if mark.id == command.id
      end
      nil
    end

    # Returns what the last command printed, from its `#mark_output` to its
    # `#mark_command_finished` or the next prompt; nil when no output is
    # marked.
    def last_command_output : String?
      screen = @pages[@page]
      last = nil
      each_command(screen.list) { |index, ref, mark| last = {index, ref, mark} }
      last.try { |(index, ref, mark)| output_text(screen, index, ref, mark) }
    end

    # Scrolls the view to the prompt of *command*, or to its output when the
    # prompt is not in the history; returns whether the command still is.
    def scroll_to_command(command : Command) : Bool
      list = shown_screen.list
      each_command(list) do |index, ref, mark|
        next unless mark.id == command.id
        scroll_view(view_top - (prompt_index(list, index, ref, mark) || index))
        return true
      end
      false
    end

    # Notes on the cursor's row that a command's output starts there.
    private def open_command : Nil
      @running_command.try(&.running = false)
      @running_command = nil
      return unless @screen.same?(@pages[@page])
      ref = @screen.list[@screen.cursor.y]
      mark = CommandMark.new(@last_command_id += 1, @command_line, ref.flags.prompt?)
      ref.page.set_command_start(ref.row, mark)
      @running_command = mark
    end

    # Notes at the cursor that the running command's output ended.
    private def close_command(exit_code : Int32? = nil) : Nil
      return unless mark = @running_command
      @running_command = nil
      mark.running = false
      mark.exit_code = exit_code
      mark.command_line = @command_line
      return unless @screen.same?(@pages[@page])
      cursor = @screen.cursor
      ref = @screen.list[cursor.y]
      ref.page.set_command_end(ref.row, cursor.pending? ? cursor.x + 1 : cursor.x, mark)
    end

    # Yields the index and row each command's output starts on, oldest first.
    private def each_command(list : PageList, & : Int32, Ref, CommandMark ->) : Nil
      first = list.first_shown
      base = 0
      list.each_page do |page|
        if page.commands?
          page.size.times do |row|
            next if base + row < first
            if mark = page.command_start(row)
              yield base + row, Ref.new(page, row), mark
            end
          end
        end
        base += page.size
      end
    end

    private def command_of(screen : Screen, index : Int32, ref : Ref, mark : CommandMark) : Command
      list = screen.list
      top = list.active_top
      stop = output_stop(screen, index, ref, mark)
      output = index...(stop ? stop[0] + 1 : index)
      first = prompt_index(list, index, ref, mark) || index
      last = Math.max(output.end, first + 1)
      Command.new(mark.id, mark.command_line, mark.exit_code, mark.running?,
        (first - top)...(last - top), (output.begin - top)...(output.end - top))
    end

    # The index of the prompt the command was typed at: the last one above its
    # output and below the output before.
    private def prompt_index(list : PageList, index : Int32, ref : Ref, mark : CommandMark) : Int32?
      return index if mark.inline?
      first = list.first_shown
      while index > first && (above = list.offset(ref, -1))
        ref = above
        index -= 1
        return index if ref.flags.prompt?
        return if ref.flags.output?
      end
    end

    private def output_text(screen : Screen, index : Int32, ref : Ref, mark : CommandMark) : String
      return "" unless stop = output_stop(screen, index, ref, mark)
      # Blanks that wrapped, as zsh writes after a last line without a break.
      text_between(screen.list, ref, 0, stop[1], stop[2] - 1).rstrip(' ')
    end

    # The last row of the output that starts on *ref*: its index, the row and
    # the column after the output; nil when there is no output.
    private def output_stop(screen : Screen, index : Int32, ref : Ref, mark : CommandMark) : {Int32, Ref, Int32}?
      list = screen.list
      start = index
      last = nil
      loop do
        if (stop = ref.page.command_end(ref.row)) && stop[1].same?(mark)
          return stop[0] > 0 ? {index, ref, stop[0]} : last
        end
        if index > start && (ref.flags.prompt? || ref.flags.output?)
          return end_in_line(list, index, ref, mark) || last
        end
        last = {index, ref, list.cols}
        ref = list.offset(ref, 1) || break
        index += 1
      end
      # Nothing ended it: it goes to the last row with text.
      while last && last[1].cells.all?(&.blank?)
        return if last[0] == start
        last = {last[0] - 1, list.offset(last[1], -1) || return, list.cols}
      end
      last
    end

    # The end of the output of *mark* further on in the line that starts on
    # *ref*: the prompt after it shares the line, whose marks are on its
    # first row.
    private def end_in_line(list : PageList, index : Int32, ref : Ref, mark : CommandMark) : {Int32, Ref, Int32}?
      while ref.flags.wrapped?
        ref = list.offset(ref, 1) || return
        index += 1
        stop = ref.page.command_end(ref.row)
        return {index, ref, stop[0]} if stop && stop[1].same?(mark)
      end
    end
  end
end
