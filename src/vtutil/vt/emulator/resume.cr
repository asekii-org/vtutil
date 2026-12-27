require "base64"
require "crypto/subtle"

class VTUtil::Emulator
  # The most bytes an OSC 7577 sequence may hold.
  private RESUME_SEQUENCE = 4096
  # The most arguments a report may carry.
  private RESUME_ARGS = 256
  # The most seconds a report's time may be off from the clock.
  private RESUME_WINDOW = 60
  private RESUME_KEYS   = {"pid", "time", "argv", "cwd", "clear", "need", "mac"}

  # Returns the token programs sign resume reports (OSC 7577) with, nil
  # while they are ignored. Put it in the environment of the first process
  # only, as `OSC7577_TOKEN`.
  property resume_token : String? = nil

  # What a resume report asks for: a command and its directory, no command
  # for `clear`.
  private record ResumeReport, argv : Array(String)?, cwd : String?

  @resume_handler : Proc(Int32, Array(String)?, String?, Nil)? = nil
  # The time of the last accepted report, per process.
  @resume_times = {} of Int32 => Int64

  # Calls *block* with each signed resume report (OSC 7577): the process id,
  # the command it wants to be started again with, nil when it takes that
  # back, and its directory. The signature only says the sender knew
  # `#resume_token`; check that the process runs in the terminal, as
  # `Tesserula::Resume::Records#report` does.
  def on_resume(&block : Int32, Array(String)?, String? ->) : Nil
    @resume_handler = block
  end

  # OSC 7577: `key=value` pairs joined by `:`, ending in `:mac=<sha256>`.
  private def osc_program_resume(arg : String) : Nil
    token = @resume_token || return
    handler = @resume_handler || return
    return if arg.bytesize > RESUME_SEQUENCE
    at = arg.rindex(":mac=") || return
    mac = arg[at + 5..]
    return unless mac.size == 64 && mac.each_char.all? { |c| c.ascii_number? || 'a' <= c <= 'f' }
    body = arg[0, at]
    sum = Report.mac(body, token)
    return unless Crypto::Subtle.constant_time_compare(sum, mac)
    pairs = body.split(':').map(&.partition('='))
    time = pairs.find { |pr| pr[0] == "time" }.try { |pr| resume_positive?(pr[2]) ? pr[2].to_i64? : nil } || return
    return unless (Time.utc.to_unix - time).abs <= RESUME_WINDOW
    pid = pairs.find { |pr| pr[0] == "pid" }.try { |pr| resume_positive?(pr[2]) ? pr[2].to_i? : nil } || return
    return if (last = @resume_times[pid]?) && time < last
    @resume_times[pid] = time
    if report = parse_resume(pairs)
      handler.call(pid, report.argv, report.cwd)
    else
      # The command it stood for changed: its record goes.
      handler.call(pid, nil, nil)
    end
  end

  # Returns the command and directory a report asks for, no command for
  # `clear`; nil when it is malformed.
  private def parse_resume(pairs : Array({String, String, String})) : ResumeReport?
    seen = Set(String).new
    argv = cwd = clear = nil
    pairs.each do |(key, eq, value)|
      return if eq.empty? || key.empty? || !key.each_char.all?(&.ascii_lowercase?)
      return unless seen.add?(key)
      return unless value.each_char.all? { |c| c.ascii_alphanumeric? || c.in?('_', '.', ',', '+', '/', '=', '-') }
      case key
      when "argv"  then argv = value
      when "cwd"   then cwd = value
      when "clear" then clear = value
      when "need"  then return unless value.split(',').all?(&.in?(RESUME_KEYS))
      end
    end
    return if argv.nil? == clear.nil?
    if clear
      return clear == "1" ? ResumeReport.new(nil, nil) : nil
    end
    args = argv.not_nil!.split(',')
    return if args.size > RESUME_ARGS
    args = args.map { |a| a.empty? ? a : (resume_base64(a) || return) }
    first = args.first
    return if first.empty? || first.starts_with?('-') || (first.includes?('/') && !first.starts_with?('/'))
    if cwd
      cwd = resume_base64(cwd) || return
      return unless cwd.starts_with?('/')
    end
    ResumeReport.new(args, cwd)
  end

  # The UTF-8 text of *value*; nil when it is not base64, not UTF-8 or holds
  # a control character (C0, DEL, C1).
  private def resume_base64(value : String) : String?
    text = String.new(Base64.decode(value))
    text if text.valid_encoding? && text.each_char.none?(&.control?)
  rescue Base64::Error
    nil
  end

  private def resume_positive?(value : String) : Bool
    !value.empty? && value[0] != '0' && value.each_char.all?(&.ascii_number?)
  end
end
