require "./combo"
require "./sequences"

module VTUtil::Gestures
  # Actions of type *A* bound to key combos, matched by key, shifted symbol
  # or base-layout key (see `Combo.each_of`).
  #
  # ```
  # shortcuts = VTUtil::Gestures::Shortcuts(Symbol).new
  # shortcuts.bind("ctrl+shift+c", :copy).bind("ctrl+plus", :zoom_in)
  # shortcuts.match(event) # => :zoom_in for ctrl+shift+=
  # ```
  class Shortcuts(A)
    @map = {} of Combo => A

    # Binds *combo* to *action*, replacing its binding.
    #
    # Raises `ArgumentError` when *combo* does not parse (`Combo.parse`).
    def bind(combo : Combo | String, action : A) : self
      @map[combo(combo)] = action
      self
    end

    # Removes the binding of *combo*.
    def unbind(combo : Combo | String) : Nil
      @map.delete(combo(combo))
    end

    # Returns the action bound to *combo*.
    def []?(combo : Combo | String) : A?
      @map[combo(combo)]?
    end

    # Returns the action *ev* triggers: presses and repeats match, releases
    # do not.
    def match(ev : KeyEvent) : A?
      return if ev.action.release?
      Combo.each_of(ev) do |combo|
        if action = @map[combo]?
          return action
        end
      end
    end

    private def combo(c : Combo | String) : Combo
      c.is_a?(String) ? Combo.parse(c) : c
    end
  end

  # Actions of type *A* bound to sequences of key combos (leader keys,
  # `g g`, `ctrl+b>c`), walked press by press. A key that continues no
  # sequence starts over; a pause longer than `#timeout` milliseconds
  # starts over too. A sequence that begins a longer one hides it.
  #
  # ```
  # seqs = VTUtil::Gestures::KeySequences(Symbol).new
  # seqs.bind("ctrl+a c", :new_tab).bind("g g", :top)
  # seqs.feed(event) # => :top on the second g
  # seqs.pending?    # => true while a sequence is under way
  # ```
  class KeySequences(A)
    # Milliseconds a sequence waits for its next key.
    property timeout : Float64

    @sequences = Sequences(Combo, A).new

    def initialize(@timeout : Float64 = 1000.0)
    end

    # Binds the combos of *steps*, separated by blanks or joined by `>`
    # (`Gestures.steps`), to *action*.
    #
    # Raises `ArgumentError` when a step does not parse (`Combo.parse`) or
    # *steps* is empty.
    def bind(steps : String, action : A) : self
      bind(Gestures.steps(steps), action)
    end

    # :ditto:
    def bind(steps : Enumerable(Combo), action : A) : self
      @sequences.bind(steps, action)
      self
    end

    # Returns true while keys of a sequence are pressed and it is not done.
    def pending? : Bool
      @sequences.pending?
    end

    # Starts over.
    def reset : Nil
      @sequences.reset
    end

    # Returns the combos pressed of the sequence under way, none when no
    # sequence is.
    def path : Array(Combo)
      @sequences.path
    end

    # Returns the combos that continue the sequence under way, each with
    # the action it completes, or nil when more keys follow it; none when
    # no sequence is under way.
    def next_steps : Array({Combo, A?})
      @sequences.next_steps
    end

    # Returns the action the press *ev* at *now* completes; repeats,
    # releases and modifier keys pass. A sequence waits *timeout*
    # milliseconds for its next key.
    def feed(ev : KeyEvent, now : Float64 = VTUtil.now_ms, timeout : Float64 = @timeout) : A?
      return unless ev.action.press?
      return if KeyId.of(ev).modifier?
      @sequences.feed(now, timeout) { step(ev) }
    end

    private def step(ev : KeyEvent) : Combo?
      Combo.each_of(ev) { |combo| return combo if @sequences.step?(combo) }
      nil
    end
  end
end
