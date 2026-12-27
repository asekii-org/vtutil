require "./spec_helper"

private alias T = VTUtil::Terminal

private def events(t) : Array(T::AnyEvent)
  list = [] of T::AnyEvent
  t.each_event { |e| list << e }
  list
end

private def b64(s : String) : String
  Base64.strict_encode(s)
end

private def status(t, body : String) : Nil
  t.feed("\e]7501;#{body}\e\\")
end

private def root(t) : T::ProgramStatus?
  t.statuses.find { |s| s.id.empty? }
end

private def notes(t) : Array({String, String, String?, T::Notification::Urgency, T::Notification::Occasion})
  events(t).compact_map do |e|
    next unless e.is_a?(T::Event::Notification)
    n = e.notification
    {n.title, n.body, n.id, n.urgency, n.occasion}
  end
end

describe "OSC 7501 program status" do
  it "stores a root record and reports it" do
    t = term
    status(t, "state=working:progress=40:app=claude:title=#{b64("Build")}")
    s = root(t).not_nil!
    s.state.should eq T::ProgramStatus::State::Working
    s.progress.should eq 40
    s.app.should eq "claude"
    s.title.should eq "Build"
    events(t).should eq [T::Event::StatusChanged.new("", s)]
  end

  it "keeps kind only for blocked and progress only for working or blocked" do
    t = term
    status(t, "state=done:kind=question:progress=10")
    root(t).not_nil!.kind.should be_nil
    root(t).not_nil!.progress.should be_nil
    status(t, "state=blocked:kind=permission:progress=101")
    root(t).not_nil!.kind.should eq T::ProgramStatus::Kind::Permission
    root(t).not_nil!.progress.should be_nil
  end

  it "voids reports with a bad state, id or text" do
    t = term
    status(t, "state=busy")
    status(t, "state=Working")
    status(t, "state=done:id=a//b")
    status(t, "state=done:title=@@@")
    status(t, "state=done:title=#{b64("a\nb")}")
    status(t, "id=x")
    t.statuses.should be_empty
  end

  it "ignores unknown keys" do
    t = term
    status(t, "state=idle:color=red")
    root(t).not_nil!.state.idle?.should be_true
  end

  it "clears a record with its subtree, all for the root" do
    t = term
    status(t, "state=working:id=a")
    status(t, "state=working:id=a/b")
    status(t, "state=working:id=ab")
    status(t, "state=clear:id=a")
    t.statuses.map(&.id).should eq ["ab"]
    status(t, "state=clear")
    t.statuses.should be_empty
  end

  it "evicts the least recently updated record past the limit" do
    t = term
    129.times { |i| status(t, "state=idle:id=n#{i}") }
    t.statuses.size.should eq 128
    t.statuses.any? { |s| s.id == "n0" }.should be_false
  end

  it "answers the query" do
    reply(term, "\e]7501;?\e\\").should eq "\e]7501;?:states=idle,working,done,blocked,error:kinds=permission,question,auth\e\\"
  end

  it "drops working and blocked records at a prompt and on exit" do
    t = term
    status(t, "state=working:id=a")
    status(t, "state=blocked:id=b")
    status(t, "state=done:id=c")
    t.feed("\e]133;A\a")
    t.statuses.map(&.id).should eq ["c"]
    status(t, "state=working:id=a")
    t.exited
    t.statuses.map(&.id).should eq ["c"]
  end

  it "dismisses done and error records" do
    t = term
    status(t, "state=done:id=a")
    status(t, "state=error:id=b")
    status(t, "state=idle:id=c")
    t.dismiss_statuses
    t.statuses.map(&.id).should eq ["c"]
  end

  it "survives DECSTR and the alternate screen, not RIS" do
    t = term
    status(t, "state=working")
    t.feed("\e[!p\e[?1049h\e[?1049l")
    root(t).should_not be_nil
    t.feed("\ec")
    root(t).should be_nil
  end
end

describe "OSC 9;4 progress" do
  it "maps to the root record" do
    t = term
    t.feed("\e]9;4;1;30\a")
    root(t).not_nil!.progress.should eq 30
    t.feed("\e]9;4;2\a")
    root(t).not_nil!.state.error?.should be_true
    t.feed("\e]9;4;0\a")
    root(t).should be_nil
  end

  it "stops once the program reports OSC 7501" do
    t = term
    status(t, "state=idle")
    t.feed("\e]9;4;1;30\a")
    root(t).not_nil!.state.idle?.should be_true
  end
end

describe "notifications" do
  it "reads OSC 9, 777 and 99" do
    t = term
    t.feed("\e]9;hello\a")
    t.feed("\e]777;notify;Title;Body\a")
    t.feed("\e]99;i=1:d=0;Hi\a\e]99;i=1:p=body;there\a")
    t.feed("\e]99;e=1;#{b64("coded")}\a")
    normal = T::Notification::Urgency::Normal
    always = T::Notification::Occasion::Always
    notes(t).should eq [
      {"", "hello", nil, normal, always},
      {"Title", "Body", nil, normal, always},
      {"Hi", "there", "1", normal, always},
      {"coded", "", nil, normal, always},
    ]
  end

  it "reads the urgency and occasion of OSC 99" do
    t = term
    t.feed("\e]99;u=2:o=unfocused;Alarm\a\e]99;u=0:o=invisible;Later\a")
    notes(t).should eq [
      {"Alarm", "", nil, T::Notification::Urgency::Critical, T::Notification::Occasion::Unfocused},
      {"Later", "", nil, T::Notification::Urgency::Low, T::Notification::Occasion::Hidden},
    ]
  end

  it "reads OSC 99 icons, buttons, sounds, expiry, names and types" do
    t = term
    png = VTUtil::PNG.encode(Bytes.new(4 * 4, 255_u8), 2, 2)
    t.feed("\e]99;i=a:d=0:n=#{b64("nope")}:n=#{b64("x")}:N=#{b64("warn")}:f=#{b64("app")}:t=#{b64("mail")};Hi\a")
    t.feed("\e]99;i=a:d=0:p=buttons;Yes\u2028No\a")
    t.feed("\e]99;i=a:d=0:p=icon:e=1:g=ic1;#{Base64.strict_encode(png)[0, 8]}\a")
    t.feed("\e]99;i=a:d=0:p=icon:e=1;#{Base64.strict_encode(png)[8..]}\a")
    t.feed("\e]99;i=a:w=1500:s=#{b64("silent")}:a=-focus:p=body;there\a")
    t.feed("\e]99;g=ic1:w=0:s=#{b64("system")}:u=2;Again\a")
    notes = events(t).compact_map { |e| e.as?(T::Event::Notification).try(&.notification) }
    a, b = notes
    {a.title, a.body, a.id, a.icon, a.app_icon, a.app_name, a.types, a.buttons}.should eq(
      {"Hi", "there", "a", "nope", "dialog-warning", "app", ["mail"], ["Yes", "No"]})
    {a.timeout, a.sound, a.focus?, a.image.try(&.width)}.should eq({1500.milliseconds, "silent", false, 2})
    {b.timeout, b.sound, b.focus?, b.urgency, b.image.try(&.width)}.should eq({Time::Span.zero, nil, true, T::Notification::Urgency::Critical, 2})
  end

  it "answers OSC 99 clicks, closes and queries" do
    t = term
    t.feed("\e]99;i=n1:a=report:c=1:d=0;One\a\e]99;i=n1:p=buttons;A\u2028B\e\\")
    t.feed("\e]99;a=report;Two\a\e]99;i=n<3>;Three\a")
    one, two, three = events(t).compact_map { |e| e.as?(T::Event::Notification).try(&.notification) }
    three.id.should eq "n3"
    reply(t, "\e]99;i=q:p=alive;\a").should eq "\e]99;i=q:p=alive;n1,n3\a"
    one.activated(1)
    two.activated
    String.new(t.take_output).should eq "\e]99;i=n1;2\e\\\e]99;i=0;\a"
    t.feed("\e]99;i=n1:p=close;\a")
    events(t).any?(T::Event::NotificationClosed).should be_true
    one.closed!
    String.new(t.take_output).should eq "\e]99;i=n1:p=close;\e\\"
    three.closed!
    String.new(t.take_output).should eq ""
    reply(t, "\e]99;i=q:p=alive;\a").should eq "\e]99;i=q:p=alive;\a"
    reply(t, "\e]99;i=q:p=?;\a").should start_with "\e]99;i=q:p=?;a=focus,report:c=1:N=1:"
  end

  it "reports no close of a notification replaced by one of its id" do
    t = term
    t.feed("\e]99;i=r:c=1;Old\a\e]99;i=r:c=1;New\a")
    old, new = events(t).compact_map { |e| e.as?(T::Event::Notification).try(&.notification) }
    old.closed!
    String.new(t.take_output).should eq ""
    new.closed!
    String.new(t.take_output).should eq "\e]99;i=r:p=close;\a"
  end

  it "skips other parts and drops what gathers on RIS" do
    t = term
    t.feed("\e]99;i=2:p=icon;x\a\e]99;i=3:d=0;Half\a\ec\e]99;i=3;Whole\a")
    notes(t).map(&.[0]).should eq ["Whole"]
  end
end
