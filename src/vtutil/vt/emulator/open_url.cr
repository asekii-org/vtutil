require "base64"
require "uri"

module VTUtil
  # A URL a program asks the terminal to open as if the user clicked a link to
  # it (OSC 5525): *text* is what the program showed for it, when it says;
  # *remote* is set for a `file:` URL of another machine than this one, whose
  # path means nothing here.
  record OpenUrl, url : String, text : String? = nil, remote : Bool = false
end

class VTUtil::Emulator
  # The most bytes of a URL, and of its text or machine id, once decoded.
  private URL_MAX      = 8192
  private URL_TEXT_MAX = 1024

  @open_url_handler : Proc(OpenUrl, Bool)? = nil

  # Calls *block* with each URL a program asks to open for a key press or
  # click the user made in it (OSC 5525); the block handles it as a click on
  # a link and returns whether it did. Needs `Options#open_urls`.
  def on_open_url(&block : OpenUrl -> Bool) : Nil
    @open_url_handler = block
  end

  # OSC 5525: `i=<id>:s=<serial>[:t=<text>][:m=<machine id>];<url>`, the
  # values but *id* and *serial* base64, or `i=<id>:p=?` a query for support.
  # Requests without a valid id or with malformed metadata are ignored.
  private def osc_open_url(arg : String, bell : Bool) : Nil
    meta, _, payload = arg.partition(';')
    fields = {} of String => String
    meta.split(':') do |pair|
      key, eq, value = pair.partition('=')
      return if eq.empty?
      fields[key] = value
    end
    return unless (id = fields["i"]?) && activation_id?(id)
    if query = fields["p"]?
      reply = query == "?" ? ":p=?;k=m,s,t" : ":e=ENOTSUP"
    else
      code = open_url(fields, payload)
      reply = code ? ":e=#{code}" : ";ok"
    end
    osc_reply(bell) { |io| io << "5525;i=" << id << reply }
  end

  # Opens the URL of a request; returns the error code, nil once opened.
  private def open_url(fields : Hash(String, String), payload : String) : String?
    serial = fields["s"]?
    return "EINVAL" unless serial && 1 <= serial.size <= 10 && serial.each_char.all?(&.ascii_number?)
    return "EINVAL" unless (url = url_field(payload, URL_MAX)) && url.matches?(/\A[A-Za-z][A-Za-z0-9+.\-]*:/)
    text = fields["t"]?.try { |value| url_field(value, URL_TEXT_MAX) || return "EINVAL" }
    machine = fields["m"]?.try { |value| url_field(value, URL_TEXT_MAX) || return "EINVAL" }
    return "EDISABLED" unless @options.open_urls && (handler = @open_url_handler)
    return "ENOTFOCUSED" unless @focused
    return "ENOINPUT" unless take_serial?(serial.to_i64)
    handler.call(OpenUrl.new(url, text, remote_file?(url, machine))) ? nil : "EDISABLED"
  end

  # Decodes a base64 value of at most *max* bytes of UTF-8 without control
  # characters; nil when it is not one.
  private def url_field(value : String, max : Int32) : String?
    body = value.rstrip('=')
    return if body.empty? || body.size % 4 == 1
    return unless value.size - body.size <= 2 && body.each_char.all? { |ch| ch.ascii_alphanumeric? || ch.in?('+', '/') }
    bytes = Base64.decode(body + "=" * ((4 - body.size % 4) % 4))
    return if bytes.size > max
    text = String.new(bytes)
    text if text.valid_encoding? && text.each_char.none? { |ch| ch.ord < 0x20 || 0x7f <= ch.ord <= 0x9f }
  rescue Base64::Error
    nil
  end

  # Whether *url* names a file on another machine: its host is not this one,
  # or *machine*, the program's machine id, differs from this one's. A
  # missing host counts as another machine without a machine id.
  private def remote_file?(url : String, machine : String?) : Bool
    uri = URI.parse(url)
    return false unless uri.scheme.try(&.compare("file", case_insensitive: true)) == 0
    host = uri.host || ""
    own = System.hostname
    return host != own unless machine
    machine != machine_id || !host.in?("", "localhost", own)
  end
end
