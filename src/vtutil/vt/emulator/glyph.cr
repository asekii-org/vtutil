class VTUtil::Emulator
  # Glyph protocol (APC `25a1`): programs register vector glyphs (`vg`) for
  # the code points of `Terminal::GLYPH_CHARS`; every cell showing one draws
  # it. One request: `25a1;<verb>[;key=value]...[;payload]`.
  private def glyph_dispatch(data : Bytes) : Nil
    return unless @options.glyphs
    fields = String.new(data[5..]).split(';')
    verb = fields.shift? || return
    case verb
    when "s" then glyph_reply("s;fmt=vg")
    when "q" then glyph_query(glyph_keys(fields))
    when "r"
      payload = fields.pop? || ""
      glyph_register(glyph_keys(fields), payload)
    when "c" then glyph_clear(glyph_keys(fields))
    end
  end

  private def glyph_keys(fields : Array(String)) : Hash(String, String)
    keys = {} of String => String
    fields.each do |f|
      k, eq, v = f.partition('=')
      keys[k] ||= v unless eq.empty?
    end
    keys
  end

  # A code point in hex, nil when invalid or a surrogate.
  private def glyph_char(hex : String) : Char?
    return unless 0 < hex.size <= 6 && hex.each_char.all?(&.hex?)
    cp = hex.to_i(16)
    cp <= 0x10ffff && !(0xd800 <= cp <= 0xdfff) ? cp.unsafe_chr : nil
  end

  private def glyph_query(keys : Hash(String, String)) : Nil
    if g = keys["grapheme"]?
      return glyph_reply(keys.has_key?("cp") ? "q;reason=malformed_query" : "q;grapheme=#{g.downcase};reason=unsupported")
    end
    hex = keys["cp"]? || return glyph_reply("q;reason=malformed_query")
    char = glyph_char(hex) || return glyph_reply("q;reason=malformed_query")
    glyph_reply("q;cp=#{char.ord.to_s(16)};status=#{@terminal.glyph?(char) ? "glossary" : ""}")
  end

  private def glyph_register(keys : Hash(String, String), payload : String) : Nil
    reply = glyph_reply_level(keys)
    hex = keys["cp"]? || ""
    char = glyph_char(hex)
    echo = char.try(&.ord.to_s(16)) || hex.downcase
    reason = if char.nil? || !Terminal::GLYPH_CHARS.includes?(char)
               Glyphs::Reason::OutOfNamespace
             elsif (keys["fmt"]? || "glyf") != "vg"
               Glyphs::Reason::UnsupportedFormat
             else
               glyph_parse(char, keys, payload)
             end
    if reason
      glyph_reply("r;cp=#{echo};status=1;reason=#{reason.code}") if reply > 0
    else
      glyph_reply("r;cp=#{echo};status=0") if reply == 1
    end
  end

  # Registers the `vg` glyph for *char*; returns why it fails.
  private def glyph_parse(char : Char, keys : Hash(String, String), payload : String) : Glyphs::Reason?
    width = case keys["width"]?
            when nil, "1" then 1
            when "2"      then 2
            else               return Glyphs::Reason::MalformedPayload
            end
    @terminal.register_glyph(char, Terminal::Glyph.parse(payload, keys["vb"]?, keys["fit"]?, keys["align"]?, width))
    nil
  rescue e : Glyphs::Error
    e.reason
  end

  private def glyph_clear(keys : Hash(String, String)) : Nil
    reply = glyph_reply_level(keys)
    unless hex = keys["cp"]?
      @terminal.clear_glyphs
      glyph_reply("c;status=0") if reply == 1
      return
    end
    char = glyph_char(hex)
    echo = char.try(&.ord.to_s(16)) || hex.downcase
    unless char && Terminal::GLYPH_CHARS.includes?(char)
      glyph_reply("c;cp=#{echo};status=1;reason=out_of_namespace") if reply > 0
      return
    end
    @terminal.unregister_glyph(char)
    glyph_reply("c;cp=#{echo};status=0") if reply == 1
  end

  # `reply`: 0 nothing, 1 everything, 2 failures only.
  private def glyph_reply_level(keys : Hash(String, String)) : Int32
    case keys["reply"]?
    when "0" then 0
    when "2" then 2
    else          1
    end
  end

  private def glyph_reply(body : String) : Nil
    @output << "\e_25a1;" << body << "\e\\"
  end
end
