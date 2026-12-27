class VTUtil::Emulator
  # The longest OSC 7501 sequence read.
  private STATUS_SEQUENCE = 4096
  private STATUS_QUERY    = "7501;?:states=idle,working,done,blocked,error:kinds=permission,question,auth"

  # Set by the first OSC 7501; OSC 9;4 stops mapping to the root record
  # until RIS.
  @status_reported = false

  # Removes the `Done` and `Error` program statuses, for when the user has
  # seen them. A key press or getting the focus does it too.
  def dismiss_statuses : Nil
    drop_statuses { |s| s.state.done? || s.state.error? }
  end

  # Tells the emulator its program ended: the statuses of work in progress
  # (`Working`, `Blocked`) are removed.
  def exited : Nil
    drop_statuses { |s| s.state.working? || s.state.blocked? }
  end

  # OSC 7501: `key=value` pairs joined by `:`, or `?`.
  private def osc_program_status(arg : String, bell : Bool) : Nil
    return osc_reply(bell, &.<<(STATUS_QUERY)) if arg == "?"
    return if arg.bytesize > STATUS_SEQUENCE
    state = id = kind = progress = app = title = message = nil
    arg.split(':') do |pair|
      key, eq, value = pair.partition('=')
      key = key.strip
      value = value.strip
      next if eq.empty? || key.empty? || key.size > 16 || !key.each_char.all?(&.ascii_lowercase?)
      case key
      when "title" then title = value
      when "msg"   then message = value
      else
        next unless value.each_char.all? { |c| c.ascii_alphanumeric? || c.in?('_', '.', ',', '+', '/', '=', '-') }
        case key
        when "state"    then state = value
        when "id"       then id = value
        when "kind"     then kind = value
        when "progress" then progress = value
        when "app"      then app = value
        end
      end
    end
    return unless state
    return if id && !status_id?(id)
    id ||= ""
    @status_reported = true
    return clear_statuses(id) if state == "clear"
    return unless state.each_char.all?(&.ascii_lowercase?)
    st = Terminal::ProgramStatus::State.parse?(state) || return
    title = title.try { |t| decode_text(t, 256, 192) || return }
    message = message.try { |m| decode_text(m, 2732, 2048) || return }
    blocked = st.blocked?
    kind = blocked ? kind.try { |k| Terminal::ProgramStatus::Kind.parse?(k) if k.each_char.all?(&.ascii_lowercase?) } : nil
    progress = progress.try { |p| p.to_i?(whitespace: false) if p.each_char.all?(&.ascii_number?) }
    progress = nil unless (blocked || st.working?) && progress.try(&.in?(0..100))
    app = nil unless app.try { |a| status_name?(a) }
    @terminal.report_status(st, id: id, kind: kind, progress: progress, app: app, title: title, message: message)
  end

  private def status_id?(id : String) : Bool
    Report.id?(id)
  end

  private def status_name?(s : String) : Bool
    Report.name?(s)
  end

  # Decodes base64 *value* into one line of UTF-8 text; nil when it does not
  # decode, holds control characters or goes over *limit* (encoded) or
  # *decoded* bytes.
  private def decode_text(value : String, limit : Int32, decoded : Int32) : String?
    return if value.bytesize > limit
    pad = value.index('=')
    return if pad && (value.size % 4 != 0 || value.size - pad > 2 || value[pad..].count('=') != value.size - pad)
    return unless value.each_char.all? { |c| c.ascii_alphanumeric? || c.in?('+', '/', '=') }
    text = String.new(Base64.decode(value))
    return unless text.bytesize <= decoded && text.valid_encoding?
    text if text.each_char.none? { |c| c.ord < 0x20 || 0x7f <= c.ord <= 0x9f }
  rescue Base64::Error
    nil
  end

  # Removes status *id* and its subtree; every status for the root id `""`.
  private def clear_statuses(id : String) : Nil
    prefix = "#{id}/"
    drop_statuses { |s| id.empty? || s.id == id || s.id.starts_with?(prefix) }
  end

  # RIS: removes every status and maps OSC 9;4 again.
  private def reset_statuses : Nil
    clear_statuses("")
    @status_reported = false
  end
end
