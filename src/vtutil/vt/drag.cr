module VTUtil
  # The actions a drag and drop allows.
  @[Flags]
  enum DragAction
    Copy = 1
    Move = 2
  end

  # The program would take *mimes* of a drag over it with *action*, none
  # when empty (`Emulator#drag_over`).
  record DropAccept, mimes : Array(String), action : DragAction

  # The program reads the dropped data as *mime*: answer with
  # `Emulator#drop_data`.
  record DropRead, mime : String

  # The program is done with the drop, which it took with *action*.
  record DropFinish, action : DragAction

  # The program starts a drag of *mimes* allowing *actions*: answer with
  # `Emulator#drag_started`.
  record DragStart, mimes : Array(String), actions : DragAction

  # What a program asks of its host about drag and drop.
  alias DragEvent = DropAccept | DropRead | DropFinish | DragStart
end
