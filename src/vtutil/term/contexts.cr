module VTUtil
  class Terminal
    # Returns what a part of the output comes from: another machine, user or
    # program, as systemd marks it for terminals (OSC 3008). *name* is that of
    # a container or virtual machine; what is not known is nil.
    record Context, kind : Kind, name : String? = nil, user : String? = nil, hostname : String? = nil,
      directory : String? = nil, command_line : String? = nil do
      enum Kind
        Boot
        Container
        VirtualMachine
        # More privileges, as with sudo or run0.
        Elevate
        # Other privileges, not more.
        ChangePrivileges
        Subcontext
        # Another machine, as with ssh.
        Remote
        Shell
        Command
        App
        Service
        Session
      end
    end

    @contexts = [] of Context

    # The rows output from another machine or with more privileges came on:
    # from the row its context started on to the one it ended on, open while
    # it runs. Not kept for the alternate screen.
    private class Tinted
      getter context : Context
      getter list : PageList
      property start : Pin
      property stop : Pin? = nil

      def initialize(@context : Context, @list : PageList, @start : Pin)
      end
    end

    # At most this many tinted stretches are kept, the newest.
    private TINTED_MAX = 64

    @tinted = [] of Tinted

    # Returns the contexts the output is in, the innermost last.
    def contexts : Array(Context)
      @contexts.dup
    end

    # Marks the cursor's row as the start of a context inside the ones there are
    # (OSC 3008 start), for `#scroll_to_context`. Emits `Event::ContextStarted`.
    #
    # ```
    # term.start_context(:remote, user: "root", hostname: "example.org")
    # term.write("...")
    # term.end_context(0)
    # ```
    def start_context(kind : Context::Kind, *, name : String? = nil, user : String? = nil, hostname : String? = nil,
                      directory : String? = nil, command_line : String? = nil) : Context
      start_context(Context.new(kind, name, user, hostname, directory, command_line))
    end

    # :ditto:
    def start_context(context : Context) : Context
      @contexts << context
      @screen.mark(RowFlags::ContextStart)
      if Terminal.tinted?(context.kind) && !@screen.same?(@alt)
        list = @screen.list
        @tinted << Tinted.new(context, list, list.pin(0, @screen.cursor.y))
        forget_tinted(@tinted.first) if @tinted.size > TINTED_MAX
        damage
      end
      touch
      emit Event::ContextStarted.new(context)
      context
    end

    # Ends the innermost context, with the *exit_code* of what ran in it when
    # known (OSC 3008 end); nothing when there is none. Emits
    # `Event::ContextEnded`.
    def end_context(exit_code : Int32? = nil) : Nil
      return unless context = @contexts.pop?
      if Terminal.tinted?(context.kind) && (span = @tinted.reverse_each.find { |s| s.stop.nil? && s.context == context })
        span.stop = last_row(span.list)
        damage
      end
      emit Event::ContextEnded.new(context, exit_code)
    end

    # Runs the block in *context* and ends it, with any started inside and left
    # open.
    def in_context(context : Context, & : self ->) : Nil
      depth = @contexts.size
      start_context(context)
      begin
        yield self
      ensure
        while @contexts.size > depth
          end_context
        end
      end
    end

    # :nodoc:
    # Whether rows of a context of *kind* are tinted: `Remote` and `Elevate`.
    def self.tinted?(kind : Context::Kind) : Bool
      kind.remote? || kind.elevate?
    end

    # :nodoc:
    # Returns the tint of the rows the view shows, by index in the shown
    # screen's list: ranges of indexes and the kind of their context,
    # `Elevate` over `Remote` where they overlap; the alternate screen is
    # tinted all over by the contexts there are.
    def tints : Array({Range(Int32, Int32), Context::Kind})
      list = shown_screen.list
      if shown_screen.same?(@alt)
        kinds = @contexts.map(&.kind).select { |k| Terminal.tinted?(k) }
        kind = kinds.find(&.elevate?) || kinds.first? || return [] of {Range(Int32, Int32), Context::Kind}
        return [{0..Int32::MAX, kind}]
      end
      top = list.first_shown
      spans = [] of {Range(Int32, Int32), Context::Kind}
      @tinted.each do |span|
        next unless span.list.same?(list)
        from = list.index(span.start.ref)
        to = span.stop.try { |pin| list.index(pin.ref) } || Int32::MAX
        spans << {from..to, span.context.kind} if to >= top
      end
      # Elevated rows last, so they win.
      spans.sort_by! { |(_, kind)| kind.elevate? ? 1 : 0 }
    end

    # A tracked pin on the last row *list* got output on: the cursor's, or the
    # one above when the cursor is at its start.
    private def last_row(list : PageList) : Pin
      return list.pin(0, list.rows - 1) unless list.same?(@screen.list)
      cursor = @screen.cursor
      ref = list[cursor.y]
      ref = list.offset(ref, -1) || ref if cursor.x == 0
      list.track(Pin.new(ref.page, ref.row, 0))
    end

    # Takes the rows of index *a* to *b* of the screen's list out of the
    # tinted stretches, before they are erased.
    private def erase_tints(a : Int32, b : Int32) : Nil
      list = @screen.list
      @tinted.dup.each do |span|
        next unless span.list.same?(list)
        from = list.index(span.start.ref)
        to = span.stop.try { |pin| list.index(pin.ref) } || Int32::MAX
        next if to < a || from > b
        if from >= a && to <= b
          # A context still running goes on from the first row erased.
          span.stop ? forget_tinted(span) : repin(span, start: a)
        elsif from >= a
          repin(span, start: b + 1)
        elsif to <= b
          a - 1 < list.first_shown ? forget_tinted(span) : repin(span, stop: a - 1)
        end
      end
    end

    private def repin(span : Tinted, *, start : Int32? = nil, stop : Int32? = nil) : Nil
      list = span.list
      if start
        list.untrack(span.start)
        ref = list.at(start)
        span.start = list.track(Pin.new(ref.page, ref.row, 0))
      end
      if stop
        span.stop.try { |pin| list.untrack(pin) }
        ref = list.at(stop)
        span.stop = list.track(Pin.new(ref.page, ref.row, 0))
      end
    end

    private def forget_tinted(span : Tinted) : Nil
      span.list.untrack(span.start)
      span.stop.try { |pin| span.list.untrack(pin) }
      @tinted.delete(span)
    end

    private def clear_tinted : Nil
      @tinted.dup.each { |span| forget_tinted(span) }
    end

    # Scrolls the view to the *delta*th context start below its top, above it
    # when negative; returns whether there is one.
    def scroll_to_context(delta : Int32) : Bool
      scroll_to_row(delta, &.context_start?)
    end
  end
end
