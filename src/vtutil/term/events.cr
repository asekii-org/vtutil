module VTUtil
  class Terminal
    # Returns the actions of a window a terminal can ask its host for
    # (`Terminal#window_action`).
    enum WindowAction
      Deiconify
      Iconify
      Raise
      Lower
      Refresh
      Restore
      Maximize
      MaximizeVertically
      MaximizeHorizontally
      FullscreenOff
      FullscreenOn
      FullscreenToggle
      Focus
    end

    # Returns the ways a terminal asks for the user's attention
    # (`Terminal#request_attention`).
    enum Attention
      # Until the user looks.
      Yes
      # Stops asking.
      No
      # Once, such as a bounce.
      Once
      # A celebration.
      Fireworks
    end

    # Returns the clipboards text can go to (`Terminal#copy`).
    enum ClipboardTarget
      Clipboard
      Primary
      Selection
    end

    # Returns the record of a program's status, as programs report it to a
    # terminal: its *state* while working, done, blocked or failed, what it
    # waits for (*kind*), *progress* in percent, and the *app*, *title* and
    # *message* to show. Records are keyed by *id*; "" is the terminal's own.
    record ProgramStatus, id : String, state : State, kind : Kind? = nil, progress : Int32? = nil,
      app : String? = nil, title : String? = nil, message : String? = nil do
      enum State
        Idle
        Working
        Done
        Blocked
        Error
      end

      enum Kind
        Permission
        Question
        Auth
      end

      # Returns whether the program is busy or waits for the user.
      def active? : Bool
        state.working? || state.blocked?
      end
    end

    # Returns what a terminal tells its host. `Terminal#on` listens for one
    # kind.
    module Event
      # The bell rang (`Terminal#bell`).
      record Bell
      # The title changed (`Terminal#title=`).
      record Title, text : String
      # The icon title changed (`Terminal#icon_title=`).
      record IconTitle, text : String
      # The app id changed; "" is the host's own (`Terminal#app_id=`).
      record AppId, id : String
      # The terminal took a new size of *cols* x *rows* cells, or its cells
      # another size in pixels (`Terminal#cell_pixels`).
      record Resized, cols : Int32, rows : Int32
      # The terminal asks to be *cols* x *rows* cells; nil keeps one
      # (`Terminal#request_size`).
      record SizeRequest, cols : Int32?, rows : Int32?
      # Colors changed (`Terminal#colors`).
      record ColorsChanged
      # *text* goes to the clipboard *target* (`Terminal#copy`); *data* is all
      # of it by MIME type when it is more than text, and *text* then what of it
      # is, or empty.
      record Clipboard, target : ClipboardTarget, text : String, data : Hash(String, Bytes)? = nil
      # The terminal wants what the clipboard *target* holds as *mime*
      # (`Terminal#read_clipboard`); *reply* takes the data, nil for none.
      # *unavailable*, when given, is called instead where the host cannot
      # read *target* at all.
      record ClipboardRead, target : ClipboardTarget, mime : String, reply : Proc(Bytes?, Nil),
        unavailable : Proc(Nil)? = nil
      # The terminal wants the MIME types the clipboard *target* holds
      # (`Terminal#clipboard_types`), which *reply* takes.
      record ClipboardTypes, target : ClipboardTarget, reply : Proc(Array(String), Nil)
      # The working directory changed to *uri*, a `file://` URI, with its
      # *host* and *path* when it is one (`Terminal#working_directory=`).
      record WorkingDirectory, uri : String, host : String? = nil, path : String? = nil
      # A prompt started (`Terminal#mark_prompt`).
      record Prompt
      # A command started (`Terminal#mark_output`).
      record CommandStarted, command_line : String? = nil
      # A command ended with *exit_code* (`Terminal#mark_command_finished`).
      record CommandFinished, exit_code : Int32?, command_line : String? = nil
      # A context started (`Terminal#start_context`).
      record ContextStarted, context : Context
      # A context ended (`Terminal#end_context`), with the *exit_code* of what
      # ran in it when known.
      record ContextEnded, context : Context, exit_code : Int32? = nil
      # A desktop notification to show (`Terminal#notify`).
      record Notification, notification : ::VTUtil::Terminal::Notification do
        delegate title, body, to: notification
      end
      # A notification to take back (`Notification#close`).
      record NotificationClosed, notification : ::VTUtil::Terminal::Notification
      # Program status record *id* changed; *status* is nil when it was
      # removed (`Terminal#report_status`).
      record StatusChanged, id : String, status : ProgramStatus?
      # The pointer shape over the terminal changed; nil is the default
      # (`Terminal#pointer_shape=`).
      record PointerChanged, shape : PointerShape?
      # User variable *name* changed; *value* is nil when it was removed
      # (`Terminal#set_user_var`).
      record UserVar, name : String, value : String?
      # The badge changed (`Terminal#badge=`).
      record Badge, format : String
      # Keys go through the input method again, or no longer
      # (`Terminal#input_method=`).
      record InputMethod, on : Bool
      # The terminal asks its window for *action* (`Terminal#window_action`).
      record WindowOp, action : WindowAction
      # The terminal asks its window to move to *x*, *y* pixels
      # (`Terminal#move_window`).
      record WindowMove, x : Int32, y : Int32
      # The terminal asks for attention (`Terminal#request_attention`).
      record AttentionRequest, request : Attention
      # The keyboard LEDs that are lit changed (`Terminal#leds=`).
      record LedsChanged, leds : Leds
    end

    # :nodoc:
    alias AnyEvent = Event::Bell | Event::Title | Event::IconTitle | Event::AppId | Event::Resized | Event::SizeRequest |
                     Event::ColorsChanged | Event::Clipboard | Event::ClipboardRead | Event::ClipboardTypes |
                     Event::ContextStarted | Event::ContextEnded | Event::NotificationClosed | Event::WorkingDirectory | Event::Prompt |
                     Event::CommandStarted | Event::CommandFinished | Event::Notification | Event::StatusChanged |
                     Event::PointerChanged | Event::UserVar | Event::Badge | Event::InputMethod | Event::WindowOp |
                     Event::WindowMove | Event::AttentionRequest | Event::LedsChanged

    @handlers = [] of Proc(AnyEvent, Nil)

    # Calls *block* with each event of type *T* from now on, as it happens;
    # returns the handler for `#off`.
    #
    # ```
    # term.on(VTUtil::Terminal::Event::Title) { |ev| window.title = ev.text }
    # ```
    def on(type : T.class, &block : T ->) : Proc(AnyEvent, Nil) forall T
      handler = ->(ev : AnyEvent) do
        block.call(ev) if ev.is_a?(T)
        nil
      end
      @handlers << handler
      handler
    end

    # Calls *block* with every event from now on; returns the handler for
    # `#off`.
    def on_event(&block : AnyEvent ->) : Proc(AnyEvent, Nil)
      handler = ->(ev : AnyEvent) { block.call(ev); nil }
      @handlers << handler
      handler
    end

    # Stops calling *handler*, which `#on` or `#on_event` returned.
    def off(handler : Proc(AnyEvent, Nil)) : Nil
      @handlers.delete(handler)
    end

    private def emit(event : AnyEvent) : Nil
      @handlers.dup.each &.call(event)
    end
  end
end
