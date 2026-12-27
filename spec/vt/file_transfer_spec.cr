require "./spec_helper"
require "file_utils"
require "compress/zlib"

private alias FT = VTUtil::FileTransfer

private def b64(s : String | Bytes) : String
  Base64.strict_encode(s)
end

# An engine that records its replies and the requests it gets, allowing
# each with *allow* (nil: no answer).
private class Harness
  getter replies = [] of FT::Command
  getter requests = [] of FT::Request
  getter engine : FT

  def initialize(allow : Bool? = true)
    @engine = FT.new { |r| @replies << FT::Command.parse(r).not_nil! }
    @engine.on_request do |req|
      @requests << req
      @engine.answer(req.id, allow) unless allow.nil?
    end
  end

  def <<(command : String) : self
    @engine.handle(command)
    self
  end

  def statuses : Array(String)
    @replies.select(&.action.status?).map(&.status)
  end
end

private def with_dir(&)
  dir = File.tempname("termutil-ft")
  Dir.mkdir_p(dir)
  yield dir
ensure
  FileUtils.rm_rf(dir) if dir
end

private def signature_of(old : Bytes) : Bytes
  sig = IO::Memory.new
  signer = FT::Delta::Signer.new(IO::Memory.new(old), old.size.to_i64)
  while signer.write(sig, 4096)
  end
  sig.to_slice
end

private def delta_from(signature : Bytes, new : Bytes) : Bytes
  differ = FT::Delta::Differ.new(IO::Memory.new(new))
  differ.add_signature(signature[0, signature.size // 2], false)
  differ.add_signature(signature[signature.size // 2..], true)
  delta = IO::Memory.new
  while differ.write(delta, 1000)
  end
  delta.to_slice
end

private def delta_of(old : Bytes, new : Bytes) : Bytes
  delta_from(signature_of(old), new)
end

private def apply_delta(old : Bytes, delta : Bytes) : Bytes
  path = File.tempname("vtutil-delta")
  File.write(path, old)
  result = IO::Memory.new
  File.open(path) do |source|
    patcher = FT::Delta::Patcher.new(source, result, FT::Delta.block_size(old.size.to_i64))
    0.step(to: delta.size - 1, by: 777) { |at| patcher.feed(delta[at, Math.min(777, delta.size - at)]) }
    patcher.finish
  end
  result.to_slice
ensure
  File.delete?(path) if path
end

private def delta_round_trip(old : Bytes, new : Bytes) : Bytes
  apply_delta(old, delta_of(old, new))
end

describe VTUtil::FileTransfer do
  it "parses and writes commands" do
    c = FT::Command.parse("ac=file;id=a;fid=f;n=#{b64("x y")};mod=5;prm=420;d=#{b64("hi")};zz=1").not_nil!
    c.action.file?.should be_true
    {c.id, c.file_id, c.name, c.mtime, c.permissions, String.new(c.data)}.should eq({"a", "f", "x y", 5, 420, "hi"})
    FT::Command.parse(c.to_s).not_nil!.name.should eq "x y"
    # unpadded, as kitty's kitten reads it, and read back without padding
    c.to_s.should_not contain '='.to_s + ";"
    c.to_s.should contain "n=eCB5;"
    FT::Command.parse("ac=status;id=a;st=T0s").not_nil!.status.should eq "OK"
    FT::Command.parse("ac=nope;id=a").should be_nil
    FT::Command.parse("id=a").should be_nil
    FT::Command.parse("ac=send;id=a$b").not_nil!.id.should eq "ab"
  end

  it "writes a program's files here once the user allows it" do
    with_dir do |dir|
      h = Harness.new << "ac=send;id=t1"
      h.requests.should eq [FT::Request.new("t1", FT::Access::Write)]
      path = File.join(dir, "sub", "a.txt")
      h << "ac=file;id=t1;fid=f1;n=#{b64(path)};mod=1000000000000000000;prm=384"
      h << "ac=data;id=t1;fid=f1;d=#{b64("hello ")}"
      h << "ac=end_data;id=t1;fid=f1;d=#{b64("world")}"
      h << "ac=finish;id=t1"
      h.statuses.should eq %w(OK STARTED PROGRESS OK)
      File.read(path).should eq "hello world"
      (File.info(path).permissions.value & 0o777).should eq 0o600
      File.info(path).modification_time.to_unix.should eq 1_000_000_000
      h.replies.last.size.should eq 11
      h.engine.pending?.should be_false
    end
  end

  it "inflates zlib data" do
    with_dir do |dir|
      io = IO::Memory.new
      Compress::Zlib::Writer.open(io) { |z| z << "squeezed " * 100 }
      data = io.to_slice
      path = File.join(dir, "z")
      h = Harness.new << "ac=send;id=t" << "ac=file;id=t;fid=1;zip=zlib;n=#{b64(path)}"
      h << "ac=data;id=t;fid=1;d=#{b64(data[0, 10])}" << "ac=end_data;id=t;fid=1;d=#{b64(data[10..])}"
      File.read(path).should eq "squeezed " * 100
      h.statuses.last.should eq "OK"
    end
  end

  it "makes directories and links" do
    with_dir do |dir|
      h = Harness.new << "ac=send;id=t"
      d = File.join(dir, "d")
      h << "ac=file;id=t;fid=1;ft=directory;n=#{b64(d)};prm=448"
      h << "ac=file;id=t;fid=2;n=#{b64(File.join(d, "f"))}" << "ac=end_data;id=t;fid=2;d=#{b64("x")}"
      h << "ac=file;id=t;fid=3;ft=symlink;n=#{b64(File.join(d, "s"))}" << "ac=end_data;id=t;fid=3;d=#{b64("fid:2")}"
      h << "ac=file;id=t;fid=4;ft=link;n=#{b64(File.join(d, "h"))}" << "ac=end_data;id=t;fid=4;d=#{b64("fid:2")}"
      h << "ac=finish;id=t"
      File.readlink(File.join(d, "s")).should eq "f"
      File.read(File.join(d, "h")).should eq "x"
      File.info(File.join(d, "h")).same_file?(File.info(File.join(d, "f"))).should be_true
      (File.info(d).permissions.value & 0o777).should eq 0o700
    end
  end

  it "refuses to write through a symlink the transfer made" do
    with_dir do |dir|
      outside = File.join(dir, "outside")
      Dir.mkdir(outside)
      h = Harness.new << "ac=send;id=t"
      link = File.join(dir, "in", "l")
      h << "ac=file;id=t;fid=1;ft=symlink;n=#{b64(link)}" << "ac=end_data;id=t;fid=1;d=#{b64("path:#{outside}")}"
      h << "ac=file;id=t;fid=2;n=#{b64(File.join(link, "x"))}"
      h.statuses.last.should start_with "EPERM:"
      File.exists?(File.join(outside, "x")).should be_false
    end
  end

  it "sends EPERM when the user refuses, and with no one to ask" do
    with_dir do |dir|
      path = File.join(dir, "no")
      h = Harness.new(false) << "ac=send;id=t" << "ac=file;id=t;fid=1;n=#{b64(path)}"
      h.statuses.should eq ["EPERM:User refused the transfer"]
      File.exists?(path).should be_false
      replies = [] of String
      FT.new { |r| replies << r }.handle("ac=send;id=u")
      replies.size.should eq 1
      FT::Command.parse(replies[0]).not_nil!.status.should start_with "EPERM"
    end
  end

  it "waits for the answer" do
    h = Harness.new(nil) << "ac=send;id=t"
    h.replies.should be_empty
    h.engine.answer("t", true)
    h.statuses.should eq ["OK"]
    h.engine.answer("t", false)
    h.statuses.should eq ["OK"]
  end

  it "keeps quiet as asked" do
    h = Harness.new << "ac=send;id=t;q=1"
    h.replies.should be_empty
    h = Harness.new(false) << "ac=send;id=t;q=2"
    h.replies.should be_empty
  end

  it "skips the question with the right bypass password" do
    h = Harness.new(nil)
    h.engine.password = "secret"
    pw = "sha256:" + Digest::SHA256.hexdigest("t;secret")
    h << "ac=send;id=t;pw=#{b64(pw)}"
    h.requests.should be_empty
    h.statuses.should eq ["OK"]
    h << "ac=send;id=u;pw=#{b64("sha256:00")}"
    h.statuses.last.should start_with "EPERM"
  end

  it "cancels a transfer" do
    h = Harness.new << "ac=send;id=t" << "ac=cancel;id=t"
    h.statuses.should eq %w(OK CANCELED)
    h << "ac=file;id=t;fid=1;n=#{b64("x")}"
    h.statuses.size.should eq 2
  end

  it "lists and sends files to a program reading them" do
    with_dir do |dir|
      Dir.mkdir(File.join(dir, "d"))
      File.write(File.join(dir, "d", "a"), "A" * 5000)
      File.write(File.join(dir, "d", "b"), "bee")
      h = Harness.new << "ac=receive;id=r;sz=1"
      h.requests.should eq [FT::Request.new("r", FT::Access::Read)]
      h << "ac=file;id=r;fid=s;n=#{b64(File.join(dir, "d"))}"
      files = h.replies.select(&.action.file?)
      files.map { |f| File.basename(f.name) }.should eq %w(d a b)
      files.map(&.kind).should eq [FT::Kind::Directory, FT::Kind::Regular, FT::Kind::Regular]
      files[1].parent.should eq files[0].status
      files[1].size.should eq 5000
      h.statuses.should eq %w(OK OK)
      h.replies.last.name.should eq FT.home

      h.replies.clear
      h << "ac=file;id=r;fid=x;n=#{b64(File.join(dir, "d", "a"))}"
      h << "ac=file;id=r;fid=y;zip=zlib;n=#{b64(File.join(dir, "d", "b"))}"
      h.engine.pending?.should be_true
      h.engine.pump.should be_false
      a = h.replies.select { |c| c.file_id == "x" }
      a.map(&.action).should eq [FT::Action::Data, FT::Action::EndData]
      a.sum(&.data.size).should eq 5000
      zipped = IO::Memory.new
      h.replies.select { |c| c.file_id == "y" }.each { |c| zipped.write(c.data) }
      zipped.rewind
      Compress::Zlib::Reader.open(zipped, &.gets_to_end).should eq "bee"
    end
  end

  it "sends no file that was not listed" do
    with_dir do |dir|
      File.write(File.join(dir, "a"), "a")
      File.write(File.join(dir, "secret"), "s")
      h = Harness.new << "ac=receive;id=r;sz=1" << "ac=file;id=r;fid=s;n=#{b64(File.join(dir, "a"))}"
      h << "ac=file;id=r;fid=x;n=#{b64(File.join(dir, "secret"))}"
      h.statuses.last.should start_with "EPERM:"
      h.engine.pending?.should be_false
    end
  end

  it "reports a missing file" do
    with_dir do |dir|
      h = Harness.new << "ac=receive;id=r;sz=1" << "ac=file;id=r;fid=s;n=#{b64(File.join(dir, "none"))}"
      h.statuses.should eq ["OK", "ENOENT:Failed to read spec"]
      h.engine.pending?.should be_false
    end
  end

  describe "deltas" do
    it "turns an old copy into the new file with a signature and a delta" do
      random = Random.new(7)
      old = Bytes.new(50_000) { random.rand(256).to_u8 }
      changed = IO::Memory.new
      changed.write(old[0, 12_000])
      changed.write("inserted".to_slice)
      changed.write(old[12_500, 30_000])
      changed.write(Bytes.new(3000) { random.rand(256).to_u8 })
      [changed.to_slice, old, Bytes.empty, "short".to_slice].each do |new|
        [old, Bytes.empty].each do |base|
          delta_round_trip(base, new).should eq new
        end
      end
    end

    it "sends less than the file when little changed" do
      random = Random.new(3)
      old = Bytes.new(200_000) { random.rand(256).to_u8 }
      new = old.dup
      new[100_000] &+= 1
      delta = delta_of(old, new)
      delta.size.should be < 2_000
    end

    it "refuses a damaged delta" do
      with_dir do |dir|
        path = File.join(dir, "old")
        File.write(path, "old")
        File.open(path) do |source|
          patcher = FT::Delta::Patcher.new(source, IO::Memory.new, 6144)
          bad = IO::Memory.new
          bad.write_byte(1_u8)
          bad.write_bytes(3_u32, IO::ByteFormat::LittleEndian)
          bad.write("new".to_slice)
          bad.write_byte(2_u8)
          bad.write_bytes(16_u16, IO::ByteFormat::LittleEndian)
          bad.write(Bytes.new(16))
          expect_raises(FT::Failure, /does not match/) { patcher.feed(bad.to_slice) }
          expect_raises(FT::Failure, /unknown operation/) do
            FT::Delta::Patcher.new(source, IO::Memory.new, 6144).feed(Bytes[9])
          end
        end
      end
    end

    it "updates a file a program sends with a delta against the file here" do
      with_dir do |dir|
        path = File.join(dir, "a.bin")
        random = Random.new(1)
        old = Bytes.new(30_000) { random.rand(256).to_u8 }
        File.write(path, old)
        File.chmod(path, 0o640)
        new = old.dup
        new[10_000, 5].copy_from("hello".to_slice)
        h = Harness.new << "ac=send;id=t"
        h << "ac=file;id=t;fid=f;tt=rsync;n=#{b64(path)}"
        started = h.replies.find { |c| c.status == "STARTED" }.not_nil!
        started.rsync?.should be_true
        started.size.should eq 30_000
        h.engine.pending?.should be_true
        h.engine.pump.should be_false
        signature = IO::Memory.new
        sigs = h.replies.select { |c| c.file_id == "f" && (c.action.data? || c.action.end_data?) }
        sigs.last.action.end_data?.should be_true
        sigs.each { |c| signature.write(c.data) }
        delta = delta_from(signature.to_slice, new)
        h << "ac=data;id=t;fid=f;d=#{b64(delta[0, 100])}"
        h << "ac=end_data;id=t;fid=f;d=#{b64(delta[100..])}"
        h << "ac=finish;id=t"
        File.read(path).to_slice.should eq new
        (File.info(path).permissions.value & 0o777).should eq 0o640
        Dir.children(dir).should eq ["a.bin"]
        h.statuses.last.should eq "OK"
      end
    end

    it "writes the whole file without an old copy" do
      with_dir do |dir|
        path = File.join(dir, "new")
        h = Harness.new << "ac=send;id=t"
        h << "ac=file;id=t;fid=f;tt=rsync;n=#{b64(path)}"
        h.replies.find { |c| c.status == "STARTED" }.not_nil!.rsync?.should be_false
        h << "ac=end_data;id=t;fid=f;d=#{b64("plain")}" << "ac=finish;id=t"
        File.read(path).should eq "plain"
      end
    end

    it "sends a delta of a file against the program's signature" do
      with_dir do |dir|
        path = File.join(dir, "a")
        random = Random.new(5)
        theirs = Bytes.new(20_000) { random.rand(256).to_u8 }
        ours = theirs.dup
        ours[5_000, 4].copy_from("diff".to_slice)
        File.write(path, ours)
        h = Harness.new << "ac=receive;id=r;sz=1" << "ac=file;id=r;fid=s;n=#{b64(path)}"
        h << "ac=file;id=r;fid=x;tt=rsync;n=#{b64(path)}"
        h.engine.pump
        h.replies.any? { |c| c.file_id == "x" && c.action.data? }.should be_false
        signature = signature_of(theirs)
        h << "ac=data;id=r;fid=x;d=#{b64(signature[0, 30])}"
        h << "ac=end_data;id=r;fid=x;d=#{b64(signature[30..])}"
        h.engine.pump.should be_false
        delta = IO::Memory.new
        h.replies.select { |c| c.file_id == "x" && (c.action.data? || c.action.end_data?) }.each { |c| delta.write(c.data) }
        delta.size.should be < 1_000
        apply_delta(theirs, delta.to_slice).should eq ours
      end
    end
  end

  it "reaches the engine through an emulator with file_transfer on" do
    off = term
    off.emulator.file_transfer.should be_nil
    reply(off, "\e]5113;ac=send;id=t\a").should be_empty
    t = term(file_transfer: true)
    requests = [] of FT::Request
    engine = t.emulator.file_transfer.not_nil!
    engine.on_request do |req|
      requests << req
      engine.answer(req.id, true)
    end
    reply(t, "\e]5113;ac=send;id=t\a").should eq "\e]5113;ac=status;id=t;st=#{b64("OK").rstrip('=')}\e\\"
    requests.map(&.access).should eq [FT::Access::Write]
  end
end
