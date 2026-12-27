require "base64"

# OSC 99, kitty's desktop notifications: chunks gathered by id, icons by name
# or data, buttons, sounds, expiry, and replies on clicks, closes and queries.
class VTUtil::Emulator
  # The most bytes the title, body and buttons gather to, and icon data.
  private NOTIFY_BYTES      = 4096
  private NOTIFY_ICON_BYTES = 1 << 20
  # The most icons kept by `g` key and notifications kept by id.
  private NOTIFY_ICONS_MAX =  32
  private NOTIFY_LIVE_MAX  = 128

  # The icon names every terminal knows, in the freedesktop icon theme.
  private NOTIFY_ICONS = {
    "error" => "dialog-error", "warn" => "dialog-warning", "warning" => "dialog-warning",
    "info" => "dialog-information", "question" => "dialog-question", "help" => "help-browser",
    "file-manager" => "system-file-manager", "system-monitor" => "utilities-system-monitor",
    "text-editor" => "accessories-text-editor",
  }

  # The sound names every terminal knows, in the freedesktop sound theme;
  # `system` is the desktop's choice.
  private NOTIFY_SOUNDS = {
    "silent" => "silent", "error" => "dialog-error", "warn" => "dialog-warning",
    "warning" => "dialog-warning", "info" => "dialog-information", "question" => "dialog-question",
  }

  private NOTIFY_SUPPORT = "a=focus,report:c=1:N=1:o=always,unfocused,invisible:" \
                           "p=title,body,close,icon,?,alive,buttons:" \
                           "s=system,silent,error,warn,warning,info,question:u=0,1,2:w=1"

  # A notification whose chunks gather (`d=0`): its keys and parts so far.
  private class PendingNote
    getter id : String?
    property report = false
    property focus = true
    property close_report = false
    property urgency = Terminal::Notification::Urgency::Normal
    property occasion = Terminal::Notification::Occasion::Always
    property timeout : Time::Span? = nil
    property app_name : String? = nil
    property icon_key : String? = nil
    property sound : String? = nil
    getter icons = [] of String
    getter app_icons = [] of String
    getter types = [] of String
    # Decoded bytes of each part, and base64 not decoded yet.
    getter parts = {} of String => IO::Memory
    getter carries = {} of String => String

    def initialize(@id)
    end

    def text(part : String) : String
      @parts[part]?.try { |io| String.new(io.to_slice).scrub } || ""
    end
  end

  @pending_note : PendingNote? = nil
  # Notifications on the desktop by id, and those replaced by a later one.
  @live_notes = {} of String => Terminal::Notification
  @replaced_notes = Set(UInt64).new
  @note_icons = {} of String => Terminal::Image

  private def reset_notes : Nil
    @pending_note = nil
  end

  # OSC 99: `metadata;payload`.
  private def osc_kitty_notify(arg : String, bell : Bool) : Nil
    meta, _, payload = arg.partition(';')
    keys = meta.split(':').compact_map do |pair|
      key, eq, value = pair.partition('=')
      {key, value} unless eq.empty?
    end
    id = keys.reverse_each.find { |(k, _)| k == "i" }.try { |(_, v)| note_id(v) }
    part = keys.reverse_each.find { |(k, _)| k == "p" }.try(&.[1]) || "title"
    case part
    when "?"     then return osc_reply(bell) { |io| io << "99;i=" << (id || "0") << ":p=?;" << NOTIFY_SUPPORT }
    when "alive" then return osc_reply(bell) { |io| io << "99;i=" << (id || "0") << ":p=alive;" << @live_notes.keys.join(',') }
    when "close" then return id.try { |i| @live_notes[i]?.try(&.close) }
    end
    note = @pending_note
    note = @pending_note = PendingNote.new(id) unless note && note.id == id
    done = true
    encoded = false
    keys.each do |(key, value)|
      case key
      when "d" then done = value != "0"
      when "e" then encoded = value == "1"
      when "a" then note_actions(note, value)
      when "c" then note.close_report = value == "1"
      when "u" then note.urgency = Terminal::Notification::Urgency.from_value?(value.to_i? || 1) || note.urgency
      when "o"
        note.occasion = case value
                        when "unfocused" then Terminal::Notification::Occasion::Unfocused
                        when "invisible" then Terminal::Notification::Occasion::Hidden
                        else                  Terminal::Notification::Occasion::Always
                        end
      when "w"
        ms = value.to_i? || -1
        note.timeout = ms < 0 ? nil : ms.milliseconds
      when "g" then note.icon_key = note_id(value)
      when "f" then note.app_name = note_text(value)
      when "s" then note.sound = note_text(value)
      when "n" then note_text(value).try { |name| note.icons << name }
      when "N" then note_text(value).try { |name| note.app_icons << name }
      when "t" then note_text(value).try { |name| note.types << name }
      end
    end
    if part.in?("title", "body", "buttons", "icon")
      note_part(note, part, payload, encoded)
    end
    return unless done || note_full?(note)
    @pending_note = nil
    show_note(note, bell)
  end

  # Adds the chunk *payload* to *part* of *note*, decoding base64 as far as
  # whole groups of four go, or wholly at padding.
  private def note_part(note : PendingNote, part : String, payload : String, encoded : Bool) : Nil
    io = note.parts[part] ||= IO::Memory.new
    limit = part == "icon" ? NOTIFY_ICON_BYTES : NOTIFY_BYTES
    return if io.size >= limit
    unless encoded
      io << payload
      return
    end
    text = (note.carries[part]? || "") + payload.delete("\n\r ")
    cut = text.ends_with?('=') ? text.size : text.size - text.size % 4
    note.carries[part] = text[cut..]
    io.write(Base64.decode(text[0, cut])) rescue nil
  end

  private def note_full?(note : PendingNote) : Bool
    {"title", "body", "buttons"}.sum { |part| note.parts[part]?.try(&.size) || 0 } > NOTIFY_BYTES
  end

  private def note_actions(note : PendingNote, value : String) : Nil
    value.split(',') do |action|
      on = !action.starts_with?('-')
      case action.lchop('-')
      when "report" then note.report = on
      when "focus"  then note.focus = on
      end
    end
  end

  # The text of base64 *value*, nil when empty or damaged.
  private def note_text(value : String) : String?
    String.new(Base64.decode(value)).scrub.presence
  rescue Base64::Error
    nil
  end

  # *value* with the characters an id may not hold dropped, nil when none
  # are left.
  private def note_id(value : String) : String?
    value.delete { |c| !(c.ascii_alphanumeric? || c.in?('_', '-', '+', '.')) }.presence
  end

  private def show_note(pending : PendingNote, bell : Bool) : Nil
    title = pending.text("title")
    body = pending.text("body")
    return if title.empty? && body.empty?
    title, body = body, "" if title.empty?
    image = note_image(pending)
    icon = pending.icons.first?.try { |name| NOTIFY_ICONS[name]? || name }
    app_icon = pending.app_icons.first?.try { |name| NOTIFY_ICONS[name]? || name }
    sound = pending.sound.try { |name| name == "system" ? nil : NOTIFY_SOUNDS[name]? || name }
    buttons = pending.text("buttons").split('\u2028', remove_empty: true)
    note = @terminal.notify(title, body, id: pending.id, icon: icon, image: image, urgency: pending.urgency,
      occasion: pending.occasion, buttons: buttons, timeout: pending.timeout, sound: sound,
      app_name: pending.app_name, app_icon: app_icon, types: pending.types, focus: pending.focus)
    track_note(pending, note, bell)
  end

  # The icon of *pending*: its data, kept by its `g` key, or the data kept.
  private def note_image(pending : PendingNote) : Terminal::Image?
    key = pending.icon_key
    data = pending.parts["icon"]?
    if data && data.size > 0
      image = Terminal::Image.decode?(data.to_slice)
      if image && key
        @note_icons.delete(key)
        @note_icons.shift? if @note_icons.size >= NOTIFY_ICONS_MAX
        @note_icons[key] = image
      end
      image
    elsif key && (image = @note_icons.delete(key))
      # Used last: kept longest.
      @note_icons[key] = image
    end
  end

  # Keeps *note* by id, and answers clicks and closes as *pending* asks.
  private def track_note(pending : PendingNote, note : Terminal::Notification, bell : Bool) : Nil
    reply_id = pending.id || "0"
    if id = pending.id
      @live_notes.delete(id).try { |old| @replaced_notes << old.object_id }
      @live_notes.shift? if @live_notes.size >= NOTIFY_LIVE_MAX
      @live_notes[id] = note
    end
    if pending.report
      note.on_activate do |button|
        osc_reply(bell) { |io| io << "99;i=" << reply_id << ';' << button.try(&.+ 1) }
        flush
      end
    end
    close_report = pending.close_report
    note.on_close do
      pending.id.try { |id| @live_notes.delete(id) if @live_notes[id]?.same?(note) }
      next if @replaced_notes.delete(note.object_id)
      if close_report
        osc_reply(bell) { |io| io << "99;i=" << reply_id << ":p=close;" }
        flush
      end
    end
  end
end
