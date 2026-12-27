require "../tmux/session"

module VTUtil
  # What happens to a tmux control mode session (`Emulator#on_tmux`).
  enum TmuxEvent
    # tmux started control mode (`tmux -CC`); see `Emulator#tmux`.
    Started
    # tmux's windows, panes or pane screens changed.
    Changed
    # tmux left control mode.
    Ended
  end
end

class VTUtil::Emulator
  # Returns the tmux control mode session running in the program, nil when
  # there is none.
  getter tmux : Tmux::Session? = nil
  @tmux_data = IO::Memory.new
  @tmux_changed = false
  @tmux_handler : Proc(TmuxEvent, Nil)? = nil

  # Calls *block* when tmux starts or ends control mode, or its windows,
  # panes or pane screens change. While it runs, the terminal shows nothing
  # of it: show the panes of `#tmux` instead.
  def on_tmux(&block : TmuxEvent ->) : Nil
    @tmux_handler = block
  end

  # Hands the bytes of a control mode session read so far to it.
  private def flush_tmux : Nil
    if @dcs.tmux? && @tmux.nil?
      @tmux = Tmux::Session.new(self, @terminal.cols, @terminal.rows)
      @tmux_handler.try &.call(TmuxEvent::Started)
    end
    if (session = @tmux) && !@tmux_data.empty?
      data = @tmux_data.to_slice.dup
      @tmux_data.clear
      session.feed(data)
    end
    if @tmux_changed
      @tmux_changed = false
      @tmux_handler.try &.call(TmuxEvent::Changed)
    end
  end

  private def tmux_ended : Nil
    return unless @tmux
    @tmux = nil
    @tmux_data.clear
    @tmux_handler.try &.call(TmuxEvent::Ended)
  end

  protected def tmux_write(text : String) : Nil
    @output << text
    flush
  end

  protected def tmux_changed : Nil
    @tmux_changed = true
  end
end
