module VTUtil
  class Terminal
    # Holds a desktop notification (`Terminal#notify`) and tells what the user
    # does with it, where the host can.
    class Notification
      # Returns how much a notification wants to be seen.
      enum Urgency
        Low
        Normal
        Critical
      end

      # Returns when a notification shows.
      enum Occasion
        Always
        # Only while the window does not have the focus.
        Unfocused
        # Only while the window cannot be seen.
        Hidden
      end

      getter title : String
      getter body : String
      # Returns the id by which a later notification replaces this one.
      getter id : String?
      # Returns the icon's name in the icon theme or the path of its file.
      getter icon : String?
      # Returns the picture shown as the icon, before `#icon`.
      getter image : Image?
      getter urgency : Urgency
      getter occasion : Occasion
      # Returns the labels of the buttons.
      getter buttons : Array(String)
      # Returns how long it shows, nil for the desktop's choice.
      getter timeout : Time::Span?
      # Returns the name of a sound in the sound theme, nil for the desktop's
      # choice.
      getter sound : String?
      # Returns the name of the program it comes from, nil for the terminal's.
      getter app_name : String?
      # Returns the icon's name of the program it comes from, shown apart from
      # `#icon` where the desktop can.
      getter app_icon : String?
      # Returns the kinds it is of, by which users filter them out.
      getter types : Array(String)
      # Returns whether a click brings the window to the front.
      getter? focus : Bool
      getter? closed = false

      @activate_handlers = [] of Proc(Int32?, Nil)
      @close_handlers = [] of Proc(Nil)

      # :nodoc:
      def initialize(@title, @body, @id, @icon, @image, @urgency, @occasion, @buttons, @timeout, @sound,
                     @app_name, @app_icon, @types, @focus, &@take_back : Notification ->)
      end

      # Calls *block* when the user clicks the notification, with the index of
      # the button, nil for the notification itself.
      def on_activate(&block : Int32? ->) : self
        @activate_handlers << ->(button : Int32?) { block.call(button); nil }
        self
      end

      # Calls *block* once the notification is gone, whoever closed it.
      def on_close(&block : ->) : self
        @close_handlers << -> { block.call; nil }
        self
      end

      # Takes the notification back. Emits `Event::NotificationClosed`.
      def close : Nil
        @take_back.call(self) unless closed?
      end

      # Tells that the user clicked the button *button*, or the notification
      # itself when nil; for hosts.
      def activated(button : Int32? = nil) : Nil
        return if closed? || (button && !(0 <= button < @buttons.size))
        @activate_handlers.each &.call(button)
      end

      # Tells that the notification is gone; for hosts.
      def closed! : Nil
        return if closed?
        @closed = true
        @close_handlers.each &.call
      end
    end

    # Shows a desktop notification (OSC 9, 99, 777) and returns it, to hear of
    # clicks or take it back. Emits `Event::Notification`.
    #
    # *id* replaces the last one of that id. *icon* names an icon or a file,
    # *image* is a picture in its place, *buttons* are the labels of buttons,
    # *timeout* how long it shows (zero: until closed) and *sound* a name from
    # the sound theme, `"silent"` for none. *app_name* and *app_icon* name
    # the program it comes from, *types* are kinds to filter by, and *focus*
    # brings the window to the front on a click.
    #
    # ```
    # note = term.notify("Build failed", "3 errors", urgency: :critical, buttons: ["Show", "Retry"])
    # note.on_activate { |button| retry if button == 1 }
    # ```
    def notify(title : String, body : String = "", *, id : String? = nil, icon : String? = nil, image : Image? = nil,
               urgency : Notification::Urgency = Notification::Urgency::Normal,
               occasion : Notification::Occasion = Notification::Occasion::Always,
               buttons : Array(String) = [] of String, timeout : Time::Span? = nil,
               sound : String? = nil, app_name : String? = nil, app_icon : String? = nil,
               types : Array(String) = [] of String, focus : Bool = true) : Notification
      note = Notification.new(title, body, id, icon, image, urgency, occasion, buttons, timeout, sound,
        app_name, app_icon, types, focus) do |gone|
        emit Event::NotificationClosed.new(gone)
      end
      emit Event::Notification.new(note)
      note
    end
  end
end
