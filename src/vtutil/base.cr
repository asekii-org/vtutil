# API reference of `vtutil/base`, drawn from the doc comments in
# `src/vtutil/base/`; keep the two in step.
#
# Cells (cell.cr), colors (color/), keys (keys.cr), pointer shapes
# (pointer.cr), PNG (png.cr), UTF-8 (utf8.cr) and glyphs (glyphs.cr) have
# their API in their doc comments.
#
# Key gestures (gestures/combo.cr, gestures/sequences.cr,
# gestures/bindings.cr), module Gestures
#   LOCKS = Keys::LOCKS, .normalize(mods) : Mods (without the locks)
#   struct KeyId: a physical key, a Key or the code point of a text key
#     .new(key), .new(char), .new(key : Key?, code : Rune); key, code
#     .of(ev : KeyEvent), #modifier? (LeftShift to ISOLevel5Shift), #to_s
#   record Combo(mods : Mods, key : KeyId): a shortcut, or one step of a
#     key sequence
#     .parse(s) : Combo        modifiers (Mods names or `ctrl`) and a key
#                              (one character, `plus`, `space` or a Key
#                              name) joined by `+`: `ctrl+shift+t`,
#                              `alt+f4`, `ctrl+plus`, `page_up`;
#                              ArgumentError for an unknown name
#     .each_of(ev) { |combo| } the combos ev matches, most specific first:
#                              its key with its modifiers, its shifted
#                              symbol without shift (`ctrl+plus` for
#                              ctrl+shift+=), its key in the base layout
#                              (`ctrl+c` on a Cyrillic layout)
#     #binding : String        lowercase, as bindings write it (`ctrl+e`,
#                              `shift+tab`, `delete`, `page_up`); .parse
#                              reads it back. #to_s differs only in
#                              capitalizing key names (`Delete`, `PageUp`)
#     NAMED, MOD_ALIASES       the words `plus`, `space` and `ctrl`
#   class Shortcuts(A): actions bound to combos, matched as .each_of does
#     #bind(combo : Combo | String, action) : self   replaces a binding;
#                              ArgumentError when combo does not parse
#     #unbind(combo), #[]?(combo) : A?
#     #match(ev) : A?          presses and repeats match, releases do not
#       Shortcuts(Symbol).new.bind("ctrl+plus", :zoom_in).match(event)
#   class Sequences(K, A).new: actions bound to sequences of steps of any
#     type, the walk behind KeySequences
#     #bind(steps : Enumerable(K), action) : self
#     #feed(step, now = VTUtil.now_ms, timeout = nil) : A?
#     #feed(now, timeout) { step or nil } : A?   for input that can stand
#                              for several steps; #step?(step) tells which
#                              one goes on
#     #pending?, #reset, #path, #next_steps
#   class KeySequences(A).new(timeout = 1000.0): actions bound to
#     sequences of combos (`ctrl+a c`, `g g`), walked press by press. A
#     key that continues no sequence starts over, as does a pause longer
#     than #timeout ms; a sequence that begins a longer one hides it.
#     #bind(steps : String | Enumerable(Combo), action) : self
#                              steps separated by blanks; ArgumentError
#                              when one does not parse or there are none
#     #feed(ev, now = VTUtil.now_ms) : A?
#                              the action the press completes; repeats,
#                              releases and modifier keys pass
#     #pending?                keys of an unfinished sequence are pressed
#     #reset, #timeout (property, ms)
#
# Motion (motion.cr)
#   struct Spring.new(frequency = 20.0, damping = 1.0): a damped spring
#     pulling a value toward its target. frequency (rad/s) sets the speed,
#     damping the bounce: below 1.0 overshoots, 1.0 settles, above 1.0
#     creeps in. Exact for any time step; a new target keeps the velocity.
#     .snappy, .smooth (no overshoot), .bouncy (overshoots, bounces back)
#     #step(pos, vel, target, dt) : {Float64, Float64}   pos and vel after
#                              dt seconds
#   enum Ease: Linear, In (slow start), Out (slow end), InOut, OutBack
#     (slow end after a slight overshoot); #at(t) : Float64 (0.0 to 1.0)
#   struct Tween.new(duration = 0.2, ease : Ease | Symbol = Ease::Out)
#   alias Motion = Spring | Tween
#   class Track.new(value, motion = Spring.new, precision = 0.001): one
#     animated number moving from #value toward #target by #motion
#     value, velocity, target; motion and precision are properties
#     (precision: how close counts as equal, how slow as still)
#     #target=(t)              a spring keeps its velocity, a tween starts
#                              again from the current value
#     #jump(value)             sets value and target, stops
#     #settled?, #step(dt) : Bool (true while it still moves)
#       x = VTUtil::Track.new(0.0, VTUtil::Spring.snappy)
#       x.target = 10.0
#       while x.step(1 / 60)
#         draw(x.value)
#       end

require "./version"
require "./base/types"
require "./base/utf8"
require "./base/png"
require "./base/cell"
require "./base/color/color"
require "./base/keys"
require "./base/pointer"
require "./base/glyphs"
require "./base/motion"
require "./base/gestures/combo"
require "./base/gestures/sequences"
require "./base/gestures/bindings"
