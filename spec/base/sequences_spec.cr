require "spec"
require "../../src/vtutil/base"

describe VTUtil::Gestures::Sequences do
  it "walks steps of any type" do
    seqs = VTUtil::Gestures::Sequences(String, Symbol).new.bind({"g", "g"}, :top).bind({"j"}, :down)
    seqs.feed("g").should be_nil
    seqs.path.should eq ["g"]
    seqs.next_steps.should eq [{"g", :top}]
    seqs.feed("g").should eq :top
    seqs.feed("g")
    seqs.feed("j").should eq :down
    seqs.pending?.should be_false
  end

  it "waits forever without a timeout" do
    seqs = VTUtil::Gestures::Sequences(String, Symbol).new.bind({"g", "g"}, :top)
    seqs.feed("g", 0.0)
    seqs.feed("g", 1e9).should eq :top
    seqs.feed("g", 0.0, 10.0)
    seqs.feed("g", 11.0, 10.0).should be_nil
    seqs.pending?.should be_true
  end

  it "asks again for a step when it starts over" do
    seqs = VTUtil::Gestures::Sequences(Int32, Symbol).new.bind({1, 2}, :long).bind({3}, :short)
    seqs.feed(1)
    asked = 0
    seqs.feed do
      asked += 1
      {4, 3}.find { |step| seqs.step?(step) }
    end.should eq :short
    asked.should eq 2
  end

  it "completes sequences bound to false" do
    seqs = VTUtil::Gestures::Sequences(Char, Bool).new.bind({'n'}, false)
    seqs.feed('n').should be_false
    seqs.pending?.should be_false
  end

  it "rejects empty sequences" do
    expect_raises(ArgumentError, "empty key sequence") do
      VTUtil::Gestures::Sequences(Char, Bool).new.bind([] of Char, true)
    end
  end
end
