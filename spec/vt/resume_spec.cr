require "./spec_helper"
require "base64"
require "digest/sha256"

private TOKEN = "s3cret"

# The OSC 7577 report of *body*, signed with *token*.
private def signed(body : String, token = TOKEN) : String
  "\e]7577;#{body}:mac=#{Digest::SHA256.hexdigest("#{body}:#{token}")}\e\\"
end

private def b64(s : String) : String
  Base64.strict_encode(s)
end

# A terminal taking resume reports, and the reports it passed on.
private def resumable
  t = term
  t.emulator.resume_token = TOKEN
  got = [] of {Int32, Array(String)?, String?}
  t.emulator.on_resume { |pid, argv, cwd| got << {pid, argv, cwd} }
  {t, got}
end

describe "program resume (OSC 7577)" do
  it "passes on signed reports" do
    t, got = resumable
    now = Time.utc.to_unix
    t.feed(signed("pid=42:time=#{now}:argv=#{b64("vim")},#{b64("notes.md")}:cwd=#{b64("/tmp")}"))
    got.should eq [{42, ["vim", "notes.md"], "/tmp"}]
  end

  it "passes on a clear" do
    t, got = resumable
    t.feed(signed("pid=42:time=#{Time.utc.to_unix}:clear=1"))
    got.should eq [{42, nil, nil}]
  end

  it "ignores reports with a wrong signature, an old time or no token" do
    t, got = resumable
    now = Time.utc.to_unix
    t.feed(signed("pid=42:time=#{now}:argv=#{b64("vim")}", "other"))
    t.feed(signed("pid=42:time=#{now - 3600}:argv=#{b64("vim")}"))
    got.should be_empty
    t.emulator.resume_token = nil
    t.feed(signed("pid=42:time=#{now}:argv=#{b64("vim")}"))
    got.should be_empty
  end

  it "ignores reports older than the last one of the process" do
    t, got = resumable
    now = Time.utc.to_unix
    t.feed(signed("pid=42:time=#{now}:argv=#{b64("vim")}"))
    t.feed(signed("pid=42:time=#{now - 5}:argv=#{b64("nano")}"))
    got.map(&.[1]).should eq [["vim"]]
  end

  it "takes back the record of a signed report it cannot use" do
    t, got = resumable
    now = Time.utc.to_unix
    t.feed(signed("pid=42:time=#{now}:argv=#{b64("-rf")}"))
    t.feed(signed("pid=43:time=#{now}:argv=#{b64("vim")}:cwd=#{b64("rel")}"))
    got.should eq [{42, nil, nil}, {43, nil, nil}]
  end

  it "takes back the record of a report with a control character" do
    t, got = resumable
    now = Time.utc.to_unix
    t.feed(signed("pid=42:time=#{now}:argv=#{b64("vim")},#{b64("a\nb")}"))
    t.feed(signed("pid=43:time=#{now}:argv=#{b64("vim")},#{b64("a\u007Fb")}"))
    t.feed(signed("pid=44:time=#{now}:argv=#{b64("vim")}:cwd=#{b64("/tmp/\u009B")}"))
    t.feed(signed("pid=45:time=#{now}:argv=#{b64("vim")},#{b64("\0")}"))
    got.should eq [{42, nil, nil}, {43, nil, nil}, {44, nil, nil}, {45, nil, nil}]
  end
end
