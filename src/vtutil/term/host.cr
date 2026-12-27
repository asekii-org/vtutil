require "uri"

module VTUtil
  class Terminal
    # Returns the keyboard LEDs a terminal can light (DECLL).
    @[Flags]
    enum Leds : UInt8
      NumLock
      CapsLock
      ScrollLock
    end

    # Returns the volumes of a bell.
    enum BellVolume
      Off
      Low
      High
    end

    # The most titles and pointer shapes their stacks keep, and the most
    # status records.
    private TITLE_LEVELS   =  10
    private POINTER_LEVELS =  16
    private STATUS_RECORDS = 128

    getter title = ""
    getter icon_title = ""
    # Returns the app id the program asked its window for, "" for the host's
    # own.
    getter app_id = ""
    # Returns the working directory's URI, nil when it was not set.
    getter working_directory : String? = nil
    # Returns the badge format, as set: text to show over the terminal, in
    # which `\(name)` stands for the value of `#variable`.
    getter badge = ""
    getter leds = Leds::None

    # Returns the volume the host should ring the bell at (DECSWBV).
    property bell_volume = BellVolume::High
    # Returns the volume the host should ring at for typing near the right
    # margin (DECSMBV).
    property margin_bell_volume = BellVolume::High

    @titles = [] of {String?, String?}
    @pointers = [] of PointerShape
    @alt_pointers = [] of PointerShape
    @statuses = {} of String => ProgramStatus
    @user_vars = {} of String => String

    # Sets the title (OSC 2). Emits `Event::Title`, also when the title stays
    # the same: a program may set it again for the host to act on.
    def title=(text : String) : String
      @title = text
      emit Event::Title.new(text)
      text
    end

    # Sets the icon title (OSC 1). Emits `Event::IconTitle`, also when it
    # stays the same.
    def icon_title=(text : String) : String
      @icon_title = text
      emit Event::IconTitle.new(text)
      text
    end

    # Sets the app id the desktop knows the window by and matches to a
    # `.desktop` file (OSC 176); "" gives back the host's own. Emits
    # `Event::AppId`.
    def app_id=(id : String) : String
      unless id == @app_id
        @app_id = id
        emit Event::AppId.new(id)
      end
      id
    end

    # Saves the title, the icon title or both on a stack of the last 10
    # (XTWINOPS 22).
    def push_title(*, title : Bool = true, icon : Bool = true) : Nil
      @titles << {title ? @title : nil, icon ? @icon_title : nil}
      @titles.shift if @titles.size > TITLE_LEVELS
    end

    # Takes back what `#push_title` saved last, of the title if *title* and of
    # the icon title if *icon* (XTWINOPS 23); nothing when the stack is
    # empty.
    def pop_title(*, title : Bool = true, icon : Bool = true) : Nil
      return unless saved = @titles.pop?
      saved[0].try { |text| self.title = text unless text == @title } if title
      saved[1].try { |text| self.icon_title = text unless text == @icon_title } if icon
    end

    # Rings the bell (BEL). Emits `Event::Bell`.
    def bell : Nil
      emit Event::Bell.new
    end

    # Puts *text* on the clipboard *target* (OSC 52). Emits
    # `Event::Clipboard`, which the host acts on.
    def copy(text : String, target : ClipboardTarget = ClipboardTarget::Clipboard) : Nil
      emit Event::Clipboard.new(target, text)
    end

    # Puts *data* on the clipboard *target*: the same content under each of its
    # MIME types, as `String` or `Bytes`, of which the program that pastes picks
    # one (OSC 5522).
    #
    # ```
    # term.copy({"text/html" => "<b>42</b>", "text/plain" => "42"})
    # ```
    def copy(data : Hash(String, _), target : ClipboardTarget = ClipboardTarget::Clipboard) : Nil
      bytes = {} of String => Bytes
      data.each { |mime, content| bytes[mime] = content.to_slice }
      return if bytes.empty?
      text = bytes["text/plain;charset=utf-8"]? || bytes["text/plain"]?
      emit Event::Clipboard.new(target, text ? String.new(text).scrub : "", bytes)
    end

    # Puts the frame *image* shows on the clipboard *target* as a PNG.
    def copy(image : Image, target : ClipboardTarget = ClipboardTarget::Clipboard) : Nil
      copy({"image/png" => PNG.encode(image.pixels, image.width, image.height)}, target)
    end

    # Reads what the clipboard *target* holds as *mime* and calls *block* with
    # it, nil when it has nothing of that type (OSC 52, OSC 5522). Where the
    # host cannot read *target* at all, *unavailable* is called instead when
    # given. The host's handler of `Event::ClipboardRead` answers; nothing does
    # without one.
    #
    # ```
    # term.read_clipboard("image/png") do |png|
    #   term.place_image(VTUtil::Terminal::Image.decode(png)) if png
    # end
    # ```
    def read_clipboard(mime : String = "text/plain;charset=utf-8", target : ClipboardTarget = ClipboardTarget::Clipboard,
                       *, unavailable : Proc(Nil)? = nil, &block : Bytes? ->) : Nil
      emit Event::ClipboardRead.new(target, mime, block, unavailable)
    end

    # Calls *block* with the MIME types the clipboard *target* holds (see
    # `#read_clipboard`).
    def clipboard_types(target : ClipboardTarget = ClipboardTarget::Clipboard, &block : Array(String) ->) : Nil
      emit Event::ClipboardTypes.new(target, block)
    end

    # Reports the status of the program *id* (OSC 7501, OSC 9;4): its *state*,
    # what it waits for, *progress* in percent, and texts to show. Replaces the
    # last report of *id*. Emits `Event::StatusChanged`.
    #
    # ```
    # term.report_status(:working, progress: 40, title: "Compiling")
    # term.clear_status
    # ```
    def report_status(state : ProgramStatus::State, *, id : String = "", kind : ProgramStatus::Kind? = nil,
                      progress : Int32? = nil, app : String? = nil, title : String? = nil,
                      message : String? = nil) : Nil
      status = ProgramStatus.new(id, state, kind, progress.try(&.clamp(0, 100)), app, title, message)
      return if @statuses[id]? == status
      @statuses.delete(id)
      @statuses[id] = status
      emit Event::StatusChanged.new(id, status)
      clear_status(@statuses.first_key) if @statuses.size > STATUS_RECORDS
    end

    # Removes the status of the program *id*. Emits `Event::StatusChanged`.
    def clear_status(id : String = "") : Nil
      emit Event::StatusChanged.new(id, nil) if @statuses.delete(id)
    end

    # Returns the program statuses, the last changed last.
    def statuses : Array(ProgramStatus)
      @statuses.values
    end

    # Sets the working directory (OSC 7) to *directory*, an absolute path or a
    # `file://` URI. Emits `Event::WorkingDirectory`.
    #
    # Raises `ArgumentError` when it is neither.
    def working_directory=(directory : String | Path) : String
      text = directory.to_s
      if text.starts_with?('/')
        uri = "file://#{System.hostname}#{URI.encode_path(text)}"
        host, path = System.hostname, text
      elsif text.starts_with?("file://")
        uri = text
        parsed = URI.parse(text)
        host, path = parsed.host.presence, URI.decode(parsed.path)
      else
        raise ArgumentError.new("not an absolute path or file URI: #{text.inspect}")
      end
      @working_directory = uri
      emit Event::WorkingDirectory.new(uri, host, path)
      text
    end

    # Returns whether keys typed into the terminal go through the input
    # method, as by default.
    getter? input_method = true

    # Lets keys go through the input method or, off, arrive as typed: a
    # program turns it off where keys are commands, as in vim's normal mode
    # (mode 737769). Emits `Event::InputMethod`.
    def input_method=(on : Bool) : Bool
      return on if on == @input_method
      @input_method = on
      emit Event::InputMethod.new(on)
      on
    end

    # Returns the shape of the mouse pointer over the terminal, nil for the
    # default one. The main and the alternate screen have their own.
    def pointer_shape : PointerShape?
      pointers.last?
    end

    # Sets the shape of the mouse pointer (OSC 22), nil for the default one.
    # Emits `Event::PointerChanged`.
    def pointer_shape=(shape : PointerShape?) : PointerShape?
      old = pointer_shape
      pointers.pop?
      pointers << shape if shape
      pointer_changed(old)
      shape
    end

    # Sets the shape of the mouse pointer until `#pop_pointer_shape`; the last
    # 16 are kept.
    def push_pointer_shape(shape : PointerShape) : Nil
      old = pointer_shape
      pointers << shape
      pointers.shift if pointers.size > POINTER_LEVELS
      pointer_changed(old)
    end

    # Takes back the shape of the mouse pointer before the last
    # `#push_pointer_shape`.
    def pop_pointer_shape : Nil
      old = pointer_shape
      pointers.pop?
      pointer_changed(old)
    end

    # Sets the user variable *name* to *value*, nil removes it (OSC 1337
    # SetUserVar). Emits `Event::UserVar`.
    def set_user_var(name : String, value : String?) : Nil
      return if @user_vars[name]? == value
      if value
        @user_vars[name] = value
      else
        @user_vars.delete(name)
      end
      emit Event::UserVar.new(name, value)
    end

    def user_vars : Hash(String, String)
      @user_vars.dup
    end

    # Returns the badge with its variables filled in: `\(user.branch)`
    # becomes the value of user variable `branch`, unknown ones nothing.
    #
    # ```
    # term.set_user_var("branch", "main")
    # term.badge = "on \\(user.branch)"
    # term.badge_text # => "on main"
    # ```
    def badge_text : String
      @badge.gsub(/\\\(([^)]*)\)/) { variable($1.strip) || "" }
    end

    # Returns the value of iTerm2 variable *name*: `user.NAME` (see
    # `#set_user_var`), `session.columns`, `session.rows` and
    # `session.path`, the local path of `#working_directory`; nil for others.
    def variable(name : String) : String?
      case name
      when .starts_with?("user.") then @user_vars[name[5..]]?
      when "session.columns"      then cols.to_s
      when "session.rows"         then rows.to_s
      when "session.path"         then working_path
      end
    end

    # The local path of the working directory, nil when it is not a
    # `file://` URI.
    private def working_path : String?
      uri = @working_directory || return
      return unless uri.starts_with?("file://")
      URI.decode(URI.parse(uri).path).presence
    rescue URI::Error
      nil
    end

    # Sets the badge format (OSC 1337 SetBadgeFormat). Emits `Event::Badge`.
    def badge=(text : String) : String
      unless text == @badge
        @badge = text
        emit Event::Badge.new(text)
      end
      text
    end

    # Lights the keyboard LEDs *leds* and no others (DECLL). Emits
    # `Event::LedsChanged`.
    def leds=(leds : Leds) : Leds
      unless leds == @leds
        @leds = leds
        emit Event::LedsChanged.new(leds)
      end
      leds
    end

    # Asks the host for *action* on its window (XTWINOPS). Emits
    # `Event::WindowOp`.
    def window_action(action : WindowAction) : Nil
      emit Event::WindowOp.new(action)
    end

    # Asks the host to move its window to *x*, *y* pixels (XTWINOPS 3). Emits
    # `Event::WindowMove`.
    def move_window(x : Int32, y : Int32) : Nil
      emit Event::WindowMove.new(x, y)
    end

    # Asks the host for a size of *cols* x *rows* cells, nil keeps one
    # (XTWINOPS 8, DECCOLM, DECSNLS). Emits `Event::SizeRequest`.
    def request_size(cols : Int32? = nil, rows : Int32? = nil) : Nil
      emit Event::SizeRequest.new(cols, rows) if cols || rows
    end

    # Asks the host for the user's attention (OSC 1337 RequestAttention). Emits
    # `Event::AttentionRequest`.
    def request_attention(how : Attention = Attention::Yes) : Nil
      emit Event::AttentionRequest.new(how)
    end

    private def pointers : Array(PointerShape)
      @modes[Mode::AltScreen] ? @alt_pointers : @pointers
    end

    private def pointer_changed(old : PointerShape?) : Nil
      shape = pointer_shape
      emit Event::PointerChanged.new(shape) unless shape == old
    end

    # Takes back everything the host was told.
    private def reset_host : Nil
      self.input_method = true
      self.title = ""
      self.icon_title = ""
      self.app_id = ""
      self.badge = ""
      self.leds = Leds::None
      @bell_volume = @margin_bell_volume = BellVolume::High
      @titles.clear
      @working_directory = nil
      @statuses.keys.each { |id| clear_status(id) }
      @user_vars.keys.each { |name| set_user_var(name, nil) }
      old = pointer_shape
      @pointers.clear
      @alt_pointers.clear
      pointer_changed(old)
    end
  end
end
