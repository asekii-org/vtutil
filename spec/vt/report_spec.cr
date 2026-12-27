require "./spec_helper"

private alias Report = VTUtil::Report
private alias Status = VTUtil::Terminal::ProgramStatus

private UUID = "015d1c2a-1111-2222-3333-444455556666"

private def status(t : Rig, id : String = "") : Status?
  t.terminal.statuses.find(&.id.==(id))
end

# A rig taking resume reports signed with "secret"; *seen* gets them.
private def resumable(seen : Array({Int32, Array(String)?, String?})) : Rig
  t = term
  t.emulator.resume_token = "secret"
  t.emulator.on_resume { |pid, argv, cwd| seen << {pid, argv, cwd} }
  t
end

describe VTUtil::Report do
  it "builds status reports the terminal reads back" do
    t = term
    t.feed(Report.status(:working, progress: 40, app: "codex", title: "Fix bug", message: "running tests"))
    s = status(t).not_nil!
    {s.state, s.progress, s.app, s.title, s.message}.should eq({Status::State::Working, 40, "codex", "Fix bug", "running tests"})
    t.feed(Report.status(:blocked, kind: :permission, id: "build/test"))
    status(t, "build/test").not_nil!.kind.should eq Status::Kind::Permission
    t.feed(Report.clear_status("build"))
    status(t, "build/test").should be_nil
    t.feed(Report.clear_status)
    t.terminal.statuses.should be_empty
  end

  it "refuses reports the terminal would drop" do
    expect_raises(ArgumentError) { Report.status(:working, app: "has space") }
    expect_raises(ArgumentError) { Report.status(:working, id: "a//b") }
    expect_raises(ArgumentError) { Report.status(:done, kind: :question) }
    expect_raises(ArgumentError) { Report.status(:done, progress: 10) }
    expect_raises(ArgumentError) { Report.status(:working, progress: 101) }
    expect_raises(ArgumentError) { Report.status(:working, title: "a\nb") }
    expect_raises(ArgumentError) { Report.status(:working, message: "x" * 2049) }
  end

  it "signs resume reports the terminal accepts" do
    seen = [] of {Int32, Array(String)?, String?}
    t = resumable(seen)
    t.feed(Report.resume(["codex", "resume", UUID], "secret", cwd: "/tmp"))
    seen.should eq [{Process.pid.to_i32, ["codex", "resume", UUID], "/tmp"}]
    t.feed(Report.clear_resume("secret", time: Time.utc + 1.second))
    seen.last.should eq({Process.pid.to_i32, nil, nil})
  end

  it "is ignored with the wrong token" do
    seen = [] of {Int32, Array(String)?, String?}
    t = resumable(seen)
    t.feed(Report.resume(["codex", "resume", UUID], "wrong"))
    seen.should be_empty
  end

  it "refuses resume commands the terminal would reject" do
    expect_raises(ArgumentError) { Report.resume([] of String, "t") }
    expect_raises(ArgumentError) { Report.resume(["-x"], "t") }
    expect_raises(ArgumentError) { Report.resume(["bin/codex"], "t") }
    expect_raises(ArgumentError) { Report.resume(["codex"], "t", cwd: "rel") }
  end

  it "reads the token from the environment" do
    old = ENV["OSC7577_TOKEN"]?
    begin
      ENV["OSC7577_TOKEN"] = "abc"
      Report.token.should eq "abc"
      ENV["OSC7577_TOKEN"] = ""
      Report.token.should be_nil
    ensure
      old ? (ENV["OSC7577_TOKEN"] = old) : ENV.delete("OSC7577_TOKEN")
    end
  end
end
