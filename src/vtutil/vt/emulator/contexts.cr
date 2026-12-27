class VTUtil::Emulator
  # systemd's context types, by the name OSC 3008 gives them.
  private CONTEXT_KINDS = {
    "boot"       => Terminal::Context::Kind::Boot,
    "container"  => Terminal::Context::Kind::Container,
    "vm"         => Terminal::Context::Kind::VirtualMachine,
    "elevate"    => Terminal::Context::Kind::Elevate,
    "chpriv"     => Terminal::Context::Kind::ChangePrivileges,
    "subcontext" => Terminal::Context::Kind::Subcontext,
    "remote"     => Terminal::Context::Kind::Remote,
    "shell"      => Terminal::Context::Kind::Shell,
    "command"    => Terminal::Context::Kind::Command,
    "app"        => Terminal::Context::Kind::App,
    "service"    => Terminal::Context::Kind::Service,
    "session"    => Terminal::Context::Kind::Session,
  }

  # The most contexts open at once; deeper starts are ignored.
  private CONTEXT_DEPTH = 64

  # The contexts this program opened and are still open, the innermost last:
  # each id, its depth among the terminal's contexts, and the context.
  @context_ids = [] of {String, Int32, Terminal::Context}

  # OSC 3008: `start=id;field=value;…` or `end=id;field=value;…`, systemd's
  # context markers. Ending a context ends those inside it; an unknown id is
  # ignored.
  private def osc_context(arg : String) : Nil
    fields = context_fields(arg)
    # The host may end contexts too, or reset the terminal.
    open = @terminal.contexts
    @context_ids.select! { |(_, depth, context)| open[depth]? == context }
    if id = fields["start"]?.presence
      context_start(id, fields)
    elsif id = fields["end"]?.presence
      context_end(id, fields)
    end
  end

  private def context_start(id : String, fields : Hash(String, String)) : Nil
    return if @context_ids.any? { |(open, _, _)| open == id } || @context_ids.size >= CONTEXT_DEPTH
    kind = CONTEXT_KINDS[fields["type"]?]? || Terminal::Context::Kind::Subcontext
    elevated = kind.elevate? || kind.change_privileges?
    depth = @terminal.contexts.size
    context = @terminal.start_context(kind,
      name: (kind.virtual_machine? ? fields["vm"]? : fields["container"]?).presence,
      user: ((fields["targetuser"]? if elevated) || fields["user"]?).presence,
      hostname: ((fields["targethost"]? if kind.remote?) || fields["hostname"]?).presence,
      directory: fields["cwd"]?.presence,
      command_line: fields["cmdline"]?.presence)
    @context_ids << {id, depth, context}
  end

  private def context_end(id : String, fields : Hash(String, String)) : Nil
    return unless index = @context_ids.rindex { |(open, _, _)| open == id }
    depth = @context_ids[index][1]
    exit_code = fields["status"]?.try(&.to_i?) || (0 if fields["exit"]? == "success")
    # Those inside it end first, the host's too.
    (@terminal.contexts.size - depth - 1).times { @terminal.end_context }
    @terminal.end_context(exit_code)
    @context_ids.pop(@context_ids.size - index)
  end

  # The `key=value` fields of *arg*, values unescaped (`\xNN`).
  private def context_fields(arg : String) : Hash(String, String)
    fields = {} of String => String
    arg.split(';') do |pair|
      key, eq, value = pair.partition('=')
      fields[key] = context_unescape(value) unless eq.empty? || fields.has_key?(key)
    end
    fields
  end

  private def context_unescape(value : String) : String
    return value unless value.includes?('\\')
    bytes = IO::Memory.new(value.bytesize)
    reader = value.to_slice
    i = 0
    while i < reader.size
      if reader[i] == '\\'.ord && i + 3 < reader.size && reader[i + 1] == 'x'.ord &&
         (byte = String.new(reader[i + 2, 2]).to_u8?(16))
        bytes.write_byte(byte)
        i += 4
      else
        bytes.write_byte(reader[i])
        i += 1
      end
    end
    String.new(bytes.to_slice).scrub
  end

  private def reset_contexts : Nil
    @context_ids.clear
  end
end
