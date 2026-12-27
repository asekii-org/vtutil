require "spec"
require "../../src/vtutil/base"

private def settle(track : VTUtil::Track, dt : Float64 = 1 / 60, limit : Int32 = 1000) : Int32
  steps = 0
  while track.step(dt)
    steps += 1
    raise "did not settle" if steps > limit
  end
  steps
end

describe VTUtil::Spring do
  it "reaches the target without overshoot when critically damped" do
    s = VTUtil::Spring.new(20.0, 1.0)
    pos, vel = 0.0, 0.0
    120.times do
      pos, vel = s.step(pos, vel, 1.0, 1 / 60)
      (pos <= 1.0 + 1e-9).should be_true
    end
    pos.should be_close(1.0, 1e-3)
  end

  it "overshoots when under-damped" do
    s = VTUtil::Spring.bouncy
    pos, vel = 0.0, 0.0
    peak = 0.0
    120.times do
      pos, vel = s.step(pos, vel, 1.0, 1 / 60)
      peak = Math.max(peak, pos)
    end
    (peak > 1.0).should be_true
    pos.should be_close(1.0, 1e-2)
  end

  it "settles when over-damped" do
    s = VTUtil::Spring.new(20.0, 2.0)
    pos, vel = 0.0, 0.0
    600.times { pos, vel = s.step(pos, vel, 1.0, 1 / 60) }
    pos.should be_close(1.0, 1e-3)
  end

  it "gives the same result for one long step as for many short ones" do
    s = VTUtil::Spring.new(10.0, 0.7)
    a = s.step(0.0, 0.0, 1.0, 0.1)
    b = {0.0, 0.0}
    10.times { b = s.step(b[0], b[1], 1.0, 0.01) }
    a[0].should be_close(b[0], 1e-9)
    a[1].should be_close(b[1], 1e-9)
  end
end

describe VTUtil::Ease do
  it "runs from 0 to 1" do
    VTUtil::Ease.each do |e|
      e.at(0.0).should be_close(0.0, 1e-9)
      e.at(1.0).should be_close(1.0, 1e-9)
    end
    VTUtil::Ease::Out.at(0.5).should be > 0.5
    VTUtil::Ease::In.at(0.5).should be < 0.5
  end
end

describe VTUtil::Track do
  it "settles exactly on the target with a spring" do
    t = VTUtil::Track.new(0.0, VTUtil::Spring.snappy)
    t.target = 5.0
    settle(t)
    t.value.should eq 5.0
    t.settled?.should be_true
  end

  it "keeps the velocity when the target changes mid-flight" do
    t = VTUtil::Track.new(0.0, VTUtil::Spring.smooth)
    t.target = 10.0
    5.times { t.step(1 / 60) }
    v = t.velocity
    t.target = 20.0
    t.velocity.should eq v
  end

  it "runs a tween for its duration" do
    t = VTUtil::Track.new(0.0, VTUtil::Tween.new(0.5, :linear))
    t.target = 1.0
    t.step(0.25)
    t.value.should be_close(0.5, 1e-9)
    t.step(0.25).should be_false
    t.value.should eq 1.0
  end

  it "jumps without moving" do
    t = VTUtil::Track.new(0.0)
    t.target = 3.0
    t.jump(1.0)
    t.step(0.1).should be_false
    t.value.should eq 1.0
  end
end
