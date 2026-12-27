require "spec"
require "../../src/vtutil/base"

private def press(char : Char, mods = VTUtil::Mods::None, action = VTUtil::KeyAction::Press) : VTUtil::KeyEvent
  VTUtil::KeyEvent.new(code: char.ord.to_u32, mods: mods, action: action)
end

private def sequences : VTUtil::Gestures::KeySequences(Symbol)
  VTUtil::Gestures::KeySequences(Symbol).new.bind("ctrl+b c", :new).bind("ctrl+b g g", :top).bind("x", :cut)
end

private CTRL = VTUtil::Mods::Control

describe VTUtil::Gestures::KeySequences do
  it "returns the action of the last key" do
    seqs = sequences
    seqs.feed(press('x'), 0.0).should eq :cut
    seqs.feed(press('b', CTRL), 0.0).should be_nil
    seqs.pending?.should be_true
    seqs.feed(press('c'), 0.0).should eq :new
    seqs.pending?.should be_false
  end

  it "starts over with a key that does not continue the sequence" do
    seqs = sequences
    seqs.feed(press('b', CTRL), 0.0)
    seqs.feed(press('x'), 0.0).should eq :cut
    seqs.feed(press('b', CTRL), 0.0)
    seqs.feed(press('q'), 0.0).should be_nil
    seqs.pending?.should be_false
    seqs.feed(press('b', CTRL), 0.0)
    seqs.feed(press('g'), 0.0)
    seqs.feed(press('b', CTRL), 0.0).should be_nil
    seqs.path.map(&.binding).should eq ["ctrl+b"]
  end

  it "starts over after a pause" do
    seqs = sequences
    seqs.feed(press('b', CTRL), 0.0)
    seqs.feed(press('c'), 1000.0).should eq :new
    seqs.feed(press('b', CTRL), 2000.0)
    seqs.feed(press('c'), 3001.0).should be_nil
    seqs.feed(press('b', CTRL), 4000.0)
    seqs.feed(press('c'), 4100.0, 50.0).should be_nil
  end

  it "passes repeats, releases and modifier keys" do
    seqs = sequences
    seqs.feed(press('b', CTRL), 0.0)
    seqs.feed(press('q', action: VTUtil::KeyAction::Repeat), 0.0).should be_nil
    seqs.feed(press('b', CTRL, VTUtil::KeyAction::Release), 0.0).should be_nil
    seqs.feed(VTUtil::KeyEvent.new(VTUtil::Key::LeftShift), 0.0).should be_nil
    seqs.feed(press('c'), 0.0).should eq :new
  end

  it "lists the keys pressed and the ones that go on" do
    seqs = sequences
    seqs.path.should be_empty
    seqs.next_steps.should be_empty
    seqs.feed(press('b', CTRL), 0.0)
    seqs.path.map(&.binding).should eq ["ctrl+b"]
    seqs.next_steps.map { |combo, action| {combo.binding, action} }.should eq [{"c", :new}, {"g", nil}]
    seqs.reset
    seqs.pending?.should be_false
    seqs.path.should be_empty
  end

  it "matches shifted symbols and hides longer sequences" do
    seqs = VTUtil::Gestures::KeySequences(Symbol).new.bind("ctrl+plus", :zoom).bind("ctrl+plus a", :never)
    event = VTUtil::KeyEvent.new(code: '='.ord.to_u32, shifted: '+'.ord.to_u32, mods: CTRL | VTUtil::Mods::Shift)
    seqs.feed(event, 0.0).should eq :zoom
    seqs.pending?.should be_false
  end

  it "rejects empty sequences" do
    expect_raises(ArgumentError, "empty key sequence") { sequences.bind("", :none) }
  end
end
