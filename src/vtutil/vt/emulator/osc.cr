require "base64"

class VTUtil::Emulator
  # Operating system commands.
  private def osc(code : Int32, arg : String, bell : Bool) : Nil
    case code
    when 0..2
      return unless text = title_text(arg)
      @terminal.title = text unless code == 1
      @terminal.icon_title = text unless code == 2
    when 4                            then osc_palette(arg, bell)
    when 5                            then osc_special(arg, bell)
    when 7                            then osc_directory(arg)
    when 8                            then osc_link(arg)
    when 9                            then osc_conemu(arg)
    when 10..12, 13, 14, 17, 19       then osc_dynamic(code, arg, bell)
    when 21                           then osc_color_control(arg, bell)
    when 22                           then osc_pointer(arg, bell)
    when 2254                         then osc_smooth(arg, bell)
    when 52                           then osc_clipboard(arg)
    when 72                           then osc_dnd(arg)
    when 5522                         then osc_clipboard_mime(arg)
    when 7577                         then osc_program_resume(arg)
    when 5524                         then osc_activation(arg, bell)
    when 5525                         then osc_open_url(arg, bell)
    when 7501                         then osc_program_status(arg, bell)
    when 5113                         then @file_transfer.try(&.handle(arg))
    when 66                           then osc_text_size(arg)
    when 104, 105, 110..114, 117, 119 then osc_reset_colors(code, arg)
    when 133                          then osc_mark(arg)
    when 176                          then @terminal.app_id = arg
    when 3008                         then osc_context(arg)
    when 633                          then osc_vscode(arg)
    when 777                          then osc_notify(arg)
    when 99                           then osc_kitty_notify(arg, bell)
    when 1337                         then osc_iterm(arg, bell)
    when 30001                        then @terminal.colors.push
    when 30101                        then @terminal.colors.pop
    end
  end

  # ---- working directory

  # OSC 7: a `file://` URI, or a `kitty-shell-cwd://` one, whose path is not
  # %-escaped.
  private def osc_directory(uri : String) : Nil
    if rest = uri.lchop?("kitty-shell-cwd://")
      host, slash, path = rest.partition('/')
      uri = "file://#{host}/#{URI.encode_path(path)}" unless slash.empty?
    end
    self.directory = uri if uri.starts_with?("file://")
  end

  # An absolute path, maybe quoted (OSC 9;9, OSC 1337 CurrentDir).
  private def local_directory(path : String) : Nil
    path = path[1...-1] if path.size > 1 && path.starts_with?('"') && path.ends_with?('"')
    self.directory = path if path.starts_with?('/')
  end

  private def directory=(directory : String) : String
    @terminal.working_directory = directory.scrub
  rescue URI::Error | ArgumentError
    directory
  end

  # ---- links and sized text

  # OSC 8: `params;uri` starts a hyperlink, an empty URI ends it.
  private def osc_link(arg : String) : Nil
    params, _, uri = arg.partition(';')
    if uri.empty?
      @terminal.link = nil
    else
      id = params.split(':').find(&.starts_with?("id=")).try(&.lchop("id=")) || ""
      @terminal.link = Link.new(id, uri)
    end
  end

  # OSC 66: `metadata;text` draws *text* scaled (kitty's text sizing).
  private def osc_text_size(arg : String) : Nil
    meta, _, text = arg.partition(';')
    return if text.empty? || text.bytesize > 4096
    keys = {} of String => Int32
    meta.split(':') do |pair|
      key, _, value = pair.partition('=')
      value.to_i?.try { |number| keys[key] = number }
    end
    scale = keys["s"]? || 1
    width = keys["w"]? || 0
    part = nil
    if {"x", "y", "c", "r"}.any? { |key| keys[key]? }
      return unless 1 <= scale <= 7 && 1 <= width <= 7 && {"x", "y", "c", "r"}.all? { |key| (keys[key]? || 0) >= 0 }
      x, y = keys["x"]? || 0, keys["y"]? || 0
      return unless 0 <= x < scale * width && 0 <= y < scale
      c = keys["c"]?.try { |n| n > 0 ? n : nil } || scale * width - x
      r = keys["r"]?.try { |n| n > 0 ? n : nil } || scale - y
      return unless c > 0 && r > 0 && x + c <= scale * width && y + r <= scale
      part = {x, y, c, r}
    end
    @terminal.write_sized(text.scrub, scale: scale, width: width, fraction: {keys["n"]? || 0, keys["d"]? || 0},
      valign: align(keys["v"]?), halign: align(keys["h"]?), part: part)
  end

  private def align(value : Int32?) : Terminal::Align
    value.try { |number| Terminal::Align.from_value?(number) } || Terminal::Align::Start
  end

  # ---- clipboard (OSC 52)

  private CLIPBOARDS = {'c' => Terminal::ClipboardTarget::Clipboard, 'p' => Terminal::ClipboardTarget::Primary,
                        's' => Terminal::ClipboardTarget::Selection}

  # OSC 52: `targets;base64` sets the clipboard, `targets;?` asks for it, which
  # `Options#read_clipboard` has to allow.
  private def osc_clipboard(arg : String) : Nil
    names, _, data = arg.partition(';')
    targets = names.each_char.compact_map { |name| CLIPBOARDS[name]? }.to_a
    targets << Terminal::ClipboardTarget::Clipboard if names.empty?
    if data == "?"
      return unless @options.read_clipboard && (target = targets.first?)
      @terminal.read_clipboard(target: target) do |bytes|
        osc_reply(false) { |io| io << "52;" << names << ';' << Base64.strict_encode(bytes || Bytes.empty) }
        flush
      end
    else
      text = decode64(data).try { |bytes| String.new(bytes).scrub } || ""
      targets.each { |each_target| @terminal.copy(text, each_target) }
    end
  end

  private def decode64(data : String) : Bytes?
    Base64.decode(data)
  rescue Base64::Error
    nil
  end

  # ---- notifications

  # OSC 9: a notification (iTerm2), or a ConEmu command: `3;text` (the
  # title), `4;state;progress`, `9;path` (the working directory) or `12`
  # (a prompt starts).
  private def osc_conemu(arg : String) : Nil
    command, _, rest = arg.partition(';')
    case command
    when "3"  then @terminal.title = rest.scrub unless rest.empty?
    when "4"  then osc_progress(rest)
    when "9"  then local_directory(rest)
    when "12" then osc_mark("A")
    else           @terminal.notify("", arg.scrub) unless command.to_i?
    end
  end

  # OSC 9;4: `state;progress` (ConEmu, Windows Terminal).
  private def osc_progress(arg : String) : Nil
    return if @status_reported
    state, _, rest = arg.partition(';')
    progress = rest.to_i?
    case state
    when "0" then clear_statuses("")
    when "1" then @terminal.report_status(:working, progress: progress || 0)
    when "2" then @terminal.report_status(:error)
    when "3" then @terminal.report_status(:working)
    when "4" then @terminal.report_status(:blocked, progress: progress)
    end
  end

  # OSC 777: `notify;title;body` (rxvt-unicode, foot, Ghostty).
  private def osc_notify(arg : String) : Nil
    command, _, rest = arg.partition(';')
    return unless command == "notify"
    title, _, body = rest.partition(';')
    @terminal.notify(title.scrub, body.scrub)
  end
end
