module VTUtil
  # Returns a damped spring that pulls a value toward its target: the
  # *frequency* in radians per second sets the speed, the *damping* ratio
  # the bounce (below 1.0 overshoots, 1.0 settles without overshoot, above
  # 1.0 creeps in).
  #
  # Steps are exact for any time step, so uneven frames stay stable, and a
  # new target keeps the current velocity.
  #
  # ```
  # spring = VTUtil::Spring.new(frequency: 18.0, damping: 0.6)
  # pos, vel = spring.step(pos, vel, target, dt)
  # ```
  struct Spring
    getter frequency : Float64
    getter damping : Float64

    def initialize(frequency : Float64 = 20.0, damping : Float64 = 1.0)
      @frequency = Math.max(frequency, 0.0)
      @damping = Math.max(damping, 0.0)
    end

    # Returns a spring that settles quickly without overshoot.
    def self.snappy : Spring
      new(28.0, 1.0)
    end

    # Returns a spring that settles softly without overshoot.
    def self.smooth : Spring
      new(14.0, 1.0)
    end

    # Returns a spring that overshoots and bounces back.
    def self.bouncy : Spring
      new(18.0, 0.45)
    end

    # Returns the position and velocity *dt* seconds after *pos* and *vel*,
    # pulled toward *target*.
    def step(pos : Float64, vel : Float64, target : Float64, dt : Float64) : {Float64, Float64}
      return {pos, vel} if dt <= 0.0
      w = @frequency
      return {target, 0.0} if w <= 0.0
      z = @damping
      x = pos - target
      if z > 1.0 + 1e-4
        # Over-damped: two decaying exponentials.
        root = w * Math.sqrt(z * z - 1.0)
        z1 = -z * w - root
        z2 = -z * w + root
        e1 = Math.exp(z1 * dt)
        e2 = Math.exp(z2 * dt)
        inv = 1.0 / (2.0 * root)
        pp = (z2 * e1 - z1 * e2) * inv
        pv = (e2 - e1) * inv
        vp = z1 * z2 * (e1 - e2) * inv
        vv = (z2 * e2 - z1 * e1) * inv
      elsif z < 1.0 - 1e-4
        # Under-damped: a decaying oscillation.
        oz = w * z
        alpha = w * Math.sqrt(1.0 - z * z)
        e = Math.exp(-oz * dt)
        es = e * Math.sin(alpha * dt)
        ec = e * Math.cos(alpha * dt)
        ezs = es * oz / alpha
        pp = ec + ezs
        pv = es / alpha
        vp = -es * alpha - oz * ezs
        vv = ec - ezs
      else
        # Critically damped.
        e = Math.exp(-w * dt)
        te = dt * e
        tew = te * w
        pp = tew + e
        pv = te
        vp = -w * tew
        vv = e - tew
      end
      {x * pp + vel * pv + target, x * vp + vel * vv}
    end
  end

  # Selects how a `Tween` speeds up and slows down.
  enum Ease
    Linear
    # Starts slow.
    In
    # Ends slow.
    Out
    # Starts and ends slow.
    InOut
    # Ends slow after a slight overshoot.
    OutBack

    # Returns the eased progress at *t*, from 0.0 to 1.0.
    def at(t : Float64) : Float64
      t = t.clamp(0.0, 1.0)
      case self
      in .linear?   then t
      in .in?       then t * t * t
      in .out?      then 1.0 - (1.0 - t) ** 3
      in .in_out?   then t < 0.5 ? 4.0 * t * t * t : 1.0 - (-2.0 * t + 2.0) ** 3 / 2.0
      in .out_back? then 1.0 + 2.70158 * (t - 1.0) ** 3 + 1.70158 * (t - 1.0) ** 2
      end
    end
  end

  # Returns a timed change from one value to another along an `Ease`
  # curve, *duration* seconds long.
  #
  # ```
  # VTUtil::Tween.new(0.25, :out)
  # ```
  struct Tween
    getter duration : Float64
    getter ease : Ease

    def initialize(duration : Float64 = 0.2, ease : Ease | Symbol = Ease::Out)
      @duration = Math.max(duration, 0.0)
      @ease = ease.is_a?(Symbol) ? Ease.parse(ease.to_s) : ease
    end
  end

  # A `Spring` or a `Tween`.
  alias Motion = Spring | Tween

  # Returns one animated number: it moves from its value toward its
  # `#target` by its `#motion` each `#step`.
  #
  # ```
  # x = VTUtil::Track.new(0.0, VTUtil::Spring.snappy)
  # x.target = 10.0
  # while x.step(1 / 60)
  #   draw(x.value)
  # end
  # ```
  class Track
    getter value : Float64
    getter velocity : Float64 = 0.0
    getter target : Float64
    property motion : Motion
    # Returns how close the value and the target count as equal, and how
    # slow the velocity counts as still.
    property precision : Float64

    @from : Float64
    @elapsed = 0.0

    def initialize(@value : Float64, @motion : Motion = Spring.new, @precision : Float64 = 0.001)
      @target = @value
      @from = @value
    end

    # Sets the value to move toward; a spring keeps its velocity, a tween
    # starts again from the current value.
    def target=(target : Float64) : Float64
      return target if target == @target
      @target = target
      @from = @value
      @elapsed = 0.0
      target
    end

    # Sets the value and the target to *value* and stops.
    def jump(value : Float64) : Nil
      @value = @target = @from = value
      @velocity = 0.0
      @elapsed = 0.0
    end

    # Returns true when the value rests at the target.
    def settled? : Bool
      @value == @target && @velocity == 0.0
    end

    # Advances the value by *dt* seconds; returns true while it still moves.
    def step(dt : Float64) : Bool
      return false if settled?
      case m = @motion
      in Spring
        @value, @velocity = m.step(@value, @velocity, @target, dt)
        if (@value - @target).abs < @precision && @velocity.abs < @precision * 10.0
          @value = @target
          @velocity = 0.0
        end
      in Tween
        @elapsed += dt
        t = m.duration <= 0.0 ? 1.0 : @elapsed / m.duration
        last = @value
        if t >= 1.0
          @value = @target
          @velocity = 0.0
        else
          @value = @from + (@target - @from) * m.ease.at(t)
          @velocity = dt > 0.0 ? (@value - last) / dt : 0.0
        end
      end
      !settled?
    end
  end
end
