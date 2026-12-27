require "spec"
require "../../src/vtutil/vt"

# A terminal and the emulator writing to it, answering the calls of both, so
# specs read like those of a terminal that parses by itself.
class Rig
  getter terminal : VTUtil::Terminal
  getter emulator : VTUtil::Emulator

  @events = [] of VTUtil::Terminal::AnyEvent

  def initialize(@terminal, @emulator)
    @terminal.on_event { |event| @events << event }
  end

  # Yields the events of the terminal since the last call.
  def each_event(& : VTUtil::Terminal::AnyEvent ->) : Nil
    events, @events = @events, [] of VTUtil::Terminal::AnyEvent
    events.each { |event| yield event }
  end

  def text(history : Bool = true) : String
    @terminal.text(history)
  end

  def text(typed : String) : Nil
    @emulator.text(typed)
  end

  # Calls the emulator's method of that name, else the terminal's.
  macro method_missing(call)
    {% if VTUtil::Emulator.has_method?(call.name) %}
      @emulator.{{call}}
    {% else %}
      @terminal.{{call}}
    {% end %}
  end
end

# A terminal of *cols* x *rows* with *history* rows of scrollback, *pages*
# pages and *ambiguous* cells for ambiguous widths, and an emulator with the
# `VTUtil::Emulator::Options` in *options*.
def term(cols = 10, rows = 5, *, history = 10_000, pages = 6, ambiguous = 1, **options) : Rig
  terminal = VTUtil::Terminal.new(cols, rows,
    VTUtil::Terminal::Options.new(history: history, pages: pages, ambiguous: ambiguous))
  Rig.new(terminal, VTUtil::Emulator.new(terminal, VTUtil::Emulator::Options.new(**options)))
end

# What *t* sends after being fed *data*.
def reply(t : Rig, data : String) : String
  t.take_output
  t.feed(data)
  String.new(t.take_output)
end

# The rows of the main area.
def lines(t : Rig) : Array(String)
  (0...t.rows).map { |y| t.row_text(y) }
end
