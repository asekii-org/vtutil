require "base64"
require "random/secure"

module VTUtil
  # Returns a program's request to read the clipboard, which the host allows
  # or denies (`Emulator#on_clipboard_ask`) once, now or later.
  class ClipboardAsk
    # Returns the name the program gives itself, nil without one; only a
    # named request can be allowed for good.
    getter name : String?
    # Returns the MIME types it wants; `"."` is the list of types.
    getter mimes : Array(String)
    getter target : Terminal::ClipboardTarget
    @answered = false

    # :nodoc:
    def initialize(@name, @mimes, @target, &@answer : Bool, Bool ->)
    end

    # Lets the program read; with *always*, also its later requests under
    # the same name and password, as long as the emulator lives.
    def allow(always : Bool = false) : Nil
      answer(true, always && !@name.nil?)
    end

    # Refuses the request.
    def deny : Nil
      answer(false, false)
    end

    private def answer(allowed : Bool, always : Bool) : Nil
      return if @answered
      @answered = true
      @answer.call(allowed, always)
    end
  end
end

class VTUtil::Emulator
  # The MIME type that asks for the list of types (OSC 5522).
  private TARGETS_MIME = "."
  # The MIME types read and written as text.
  private TEXT_MIMES = {"text/plain", "text/plain;charset=utf-8", "UTF8_STRING", "STRING", "TEXT"}
  # The most bytes one OSC 5522 data reply carries.
  private CLIPBOARD_CHUNK = 4096
  # The most bytes a write request may hold.
  private CLIPBOARD_LIMIT = 64 * 1024 * 1024
  # The most one-time passwords of pastes kept.
  private PASTE_GRANTS = 8
  # The most passwords the host allowed for good kept.
  private CLIPBOARD_GRANTS = 16

  # A read request: what it wants, from where, and how it names itself.
  private class ClipboardRead
    getter mimes : Array(String)
    getter target : Terminal::ClipboardTarget
    getter id : String
    getter password : String
    # Whether `status=OK` went out: it waits for the first answer, so that a
    # clipboard the host cannot read gets `ENOSYS` instead.
    property? started = false

    def initialize(@mimes, @target, @id, @password)
    end
  end

  # A write request in flight: its location, id and the data per MIME type.
  private class ClipboardWrite
    getter target : Terminal::ClipboardTarget
    getter id : String
    getter data = {} of String => IO::Memory
    getter aliases = {} of String => String
    property size = 0

    def initialize(@target, @id)
    end
  end

  @clipboard_write : ClipboardWrite? = nil
  # One-time passwords of paste events, with the text pasted.
  @paste_grants = {} of String => String
  # Names and passwords the host allowed to read for good.
  @clipboard_grants = Set({String, String}).new
  @clipboard_ask : Proc(ClipboardAsk, Nil)? = nil

  # Calls *block* with each request to read the clipboard that neither
  # `Options#read_clipboard` nor an earlier answer allows. Requests named
  # with a password (OSC 5522 `name`, `pw`) can be allowed for good. Without
  # a handler such requests are refused.
  def on_clipboard_ask(&block : ClipboardAsk ->) : Nil
    @clipboard_ask = block
  end

  # OSC 5522 (kitty clipboard): `metadata[;payload]`, metadata `key=value`
  # records joined by `:`. Reads need `Options#read_clipboard`, or the
  # password of a paste event (mode 5522).
  private def osc_clipboard_mime(arg : String) : Nil
    meta, _, payload = arg.partition(';')
    m = {} of String => String
    meta.split(':').each do |rec|
      k, eq, v = rec.partition('=')
      return if eq.empty?
      m[k] = v
    end
    type = m["type"]? || ""
    begin
      {"mime", "name", "pw"}.each { |k| m[k] = String.new(Base64.decode(m[k])) if m.has_key?(k) }
    rescue Base64::Error
      clipboard_write_status(@clipboard_write, "EINVAL", abort: true) if type.in?("wdata", "walias")
      return
    end
    case type
    when "read"   then clipboard_read(m, payload)
    when "write"  then @clipboard_write = ClipboardWrite.new(clipboard_target(m), sanitize_id(m["id"]? || ""))
    when "walias" then clipboard_alias(m, payload)
    when "wdata"  then clipboard_data(m, payload)
    end
  end

  private def clipboard_target(m : Hash(String, String)) : Terminal::ClipboardTarget
    m["loc"]? == "primary" ? Terminal::ClipboardTarget::Primary : Terminal::ClipboardTarget::Clipboard
  end

  private def decode_words(payload : String) : Array(String)?
    String.new(Base64.decode(payload)).split
  rescue Base64::Error
    nil
  end

  private def clipboard_read(m : Hash(String, String), payload : String) : Nil
    return unless mimes = decode_words(payload)
    read = ClipboardRead.new(mimes, clipboard_target(m), sanitize_id(m["id"]? || ""), m["pw"]? || "")
    name = m["name"]?.try { |n| n.empty? || read.password.empty? ? nil : n }
    if text = @paste_grants.delete(read.password)
      granted_read(read, text)
    elsif @options.read_clipboard || (name && @clipboard_grants.includes?({name, read.password}))
      read_next(read, 0)
    elsif handler = @clipboard_ask
      handler.call(ClipboardAsk.new(name, read.mimes, read.target) do |allowed, always|
        if always && name && @clipboard_grants.size < CLIPBOARD_GRANTS
          @clipboard_grants << {name, read.password}
        end
        if allowed
          read_next(read, 0)
        else
          read_response(read, "EPERM")
        end
        flush
      end)
    else
      read_response(read, "EPERM")
    end
    flush
  end

  # Answers *read* from the pasted *text* a paste event granted.
  private def granted_read(read : ClipboardRead, text : String) : Nil
    read_response(read, "OK")
    read.mimes.each do |mime|
      if mime == TARGETS_MIME
        read_response(read, "DATA", mime, (text.empty? ? "" : "#{TEXT_MIMES.first}\n").to_slice)
      elsif mime.in?(TEXT_MIMES)
        read_chunks(read, mime, text.to_slice)
      end
    end
    read_response(read, "DONE")
  end

  # Asks the host for the *index*th MIME type of *read*, answers it and goes
  # on with the next; the host may answer later than asked.
  private def read_next(read : ClipboardRead, index : Int32) : Nil
    unless mime = read.mimes[index]?
      start_read(read)
      read_response(read, "DONE")
      return flush
    end
    if mime == TARGETS_MIME
      @terminal.clipboard_types(read.target) do |types|
        start_read(read)
        read_response(read, "DATA", mime, types.join { |t| "#{t}\n" }.to_slice) unless types.empty?
        read_next(read, index + 1)
      end
    else
      unavailable = -> do
        if read.started?
          read_next(read, index + 1)
        else
          read_response(read, "ENOSYS")
          flush
        end
      end
      @terminal.read_clipboard(mime, read.target, unavailable: unavailable) do |bytes|
        start_read(read)
        read_chunks(read, mime, bytes) if bytes && !bytes.empty?
        read_next(read, index + 1)
      end
    end
  end

  # Sends `status=OK` for *read* unless it went out already.
  private def start_read(read : ClipboardRead) : Nil
    return if read.started?
    read.started = true
    read_response(read, "OK")
  end

  private def read_chunks(read : ClipboardRead, mime : String, bytes : Bytes) : Nil
    offset = 0
    while offset < bytes.size
      size = Math.min(CLIPBOARD_CHUNK, bytes.size - offset)
      read_response(read, "DATA", mime, bytes[offset, size])
      offset += size
    end
  end

  private def read_response(read : ClipboardRead, status : String, mime : String = "",
                            payload : Bytes = Bytes.empty, password : String = "") : Nil
    osc_reply(false) do |io|
      io << "5522;type=read:status=" << status
      io << ":loc=primary" if status == "OK" && read.target.primary?
      io << ":id=" << read.id unless read.id.empty?
      io << ":mime=" << Base64.strict_encode(mime) unless mime.empty?
      io << ":pw=" << Base64.strict_encode(password) unless password.empty?
      io << ';' << Base64.strict_encode(payload) unless payload.empty?
    end
  end

  private def clipboard_alias(m : Hash(String, String), payload : String) : Nil
    return unless w = @clipboard_write
    mime = m["mime"]? || ""
    aliases = decode_words(payload)
    return clipboard_write_status(w, "EINVAL", abort: true) if mime.empty? || aliases.nil?
    aliases.each { |a| w.aliases[a] = mime }
  end

  private def clipboard_data(m : Hash(String, String), payload : String) : Nil
    return unless w = @clipboard_write
    mime = m["mime"]? || ""
    return clipboard_write_commit(w) if mime.empty?
    begin
      bytes = Base64.decode(payload)
    rescue Base64::Error
      return clipboard_write_status(w, "EINVAL", abort: true)
    end
    w.size += bytes.size
    return clipboard_write_status(w, "EFBIG", abort: true) if w.size > CLIPBOARD_LIMIT
    (w.data[mime] ||= IO::Memory.new).write(bytes)
  end

  # Ends the write: its data goes to the clipboard under every MIME type
  # and alias it holds.
  private def clipboard_write_commit(w : ClipboardWrite) : Nil
    @clipboard_write = nil
    data = {} of String => Bytes
    w.data.each { |mime, io| data[mime] = io.to_slice }
    w.aliases.each { |a, src| data[a] ||= data[src] if data.has_key?(src) }
    @terminal.copy(data, w.target) unless data.empty?
    clipboard_write_status(w, "DONE")
  end

  private def clipboard_write_status(w : ClipboardWrite?, status : String, abort : Bool = false) : Nil
    return unless w
    @clipboard_write = nil if abort
    osc_reply(false) do |io|
      io << "5522;type=write:status=" << status
      io << ":id=" << w.id unless w.id.empty?
    end
    flush
  end

  # Keeps the characters kitty allows in an id.
  private def sanitize_id(id : String) : String
    String.build do |io|
      count = 0
      id.each_char do |c|
        break if count == 256
        next unless c.ascii_alphanumeric? || c.in?('-', '_', '+', '.')
        io << c
        count += 1
      end
    end
  end

  # Mode 5522: tells the program text was pasted and hands it a one-time
  # password to read it with, instead of typing it.
  private def paste_event(text : String) : Nil
    password = Random::Secure.urlsafe_base64(16)
    @paste_grants.shift if @paste_grants.size >= PASTE_GRANTS
    @paste_grants[password] = text
    read = ClipboardRead.new([TARGETS_MIME], Terminal::ClipboardTarget::Clipboard, "", "")
    read_response(read, "OK", password: password)
    read_response(read, "DATA", TARGETS_MIME, "#{TEXT_MIMES.first}\n".to_slice, password)
    read_response(read, "DONE", password: password)
    flush
  end

  private def reset_clipboard : Nil
    @clipboard_write = nil
    @paste_grants.clear
    @clipboard_grants.clear
  end
end
