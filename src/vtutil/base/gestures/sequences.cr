require "../types"

module VTUtil::Gestures
  # Actions of type *A* bound to sequences of steps of type *K*, walked step by
  # step. A step that continues no sequence starts over. A sequence that begins
  # a longer one hides it.
  #
  # ```
  # seqs = VTUtil::Gestures::Sequences(String, Symbol).new
  # seqs.bind({"g", "g"}, :top)
  # seqs.feed("g") # => nil
  # seqs.feed("g") # => :top
  # ```
  class Sequences(K, A)
    private class Node(K, A)
      getter children = {} of K => Node(K, A)
      getter action : A? = nil
      # Apart from the action, which may itself be nil or false.
      getter? bound = false

      def action=(action : A) : A
        @bound = true
        @action = action
      end
    end

    @root = Node(K, A).new
    @at : Node(K, A)
    @last = 0.0
    @path = [] of K

    def initialize
      @at = @root
    end

    # Binds *steps* to *action*, replacing the action they had.
    #
    # Raises `ArgumentError` when *steps* is empty.
    def bind(steps : Enumerable(K), action : A) : self
      node = @root
      steps.each { |step| node = node.children[step] ||= Node(K, A).new }
      raise ArgumentError.new("empty key sequence") if node.same?(@root)
      node.action = action
      self
    end

    # Returns true while a sequence is begun and not done.
    def pending? : Bool
      !@at.same?(@root)
    end

    # Starts over.
    def reset : Nil
      @at = @root
      @path.clear
    end

    # Returns the steps taken of the sequence under way, none when no sequence
    # is.
    def path : Array(K)
      @path.dup
    end

    # Returns the steps that continue the sequence under way, each with the
    # action it completes, or nil when more steps follow it; none when no
    # sequence is under way.
    def next_steps : Array({K, A?})
      return [] of {K, A?} unless pending?
      @at.children.map { |step, node| {step, node.action} }
    end

    # Returns whether *step* continues the sequence under way, or begins one
    # when none is.
    def step?(step : K) : Bool
      @at.children.has_key?(step)
    end

    # Returns the action *step* at *now* completes. With a *timeout*, a
    # sequence waits that many milliseconds for its next step.
    def feed(step : K, now : Float64 = VTUtil.now_ms, timeout : Float64? = nil) : A?
      feed(now, timeout) { step }
    end

    # Returns the action completed by the step the block returns, for input
    # that can stand for several steps: the block picks one that `#step?`
    # accepts, or returns nil. It is called again when the sequence under way
    # ends without a match and the input may begin another.
    def feed(now : Float64 = VTUtil.now_ms, timeout : Float64? = nil, & : -> K?) : A?
      reset if timeout && pending? && now - @last > timeout
      @last = now
      loop do
        step = yield
        if !step.nil? && (node = @at.children[step]?)
          if node.bound?
            reset
            return node.action
          end
          @path << step
          @at = node
          return
        end
        return unless pending?
        reset
      end
    end
  end
end
