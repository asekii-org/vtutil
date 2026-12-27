require "compress/zlib"

# Saving and loading the whole state of an emulator and its terminal.
class VTUtil::Emulator
  # Raised by `Emulator#load` for data `Emulator#save` did not write, or wrote
  # in a later version.
  class SaveError < Exception
  end

  # Returns the version of what `#save` writes.
  SAVE_VERSION = 1_u16

  # The bytes that start what `#save` writes. They keep the name of the shard
  # the format comes from, so that older files stay readable.
  private SAVE_MAGIC = "tesserula-vt\n".to_slice

  # Writes the terminal to *io* as `#load` reads it back: its size, then a
  # compressed `#capture` with state and images.
  #
  # ```
  # File.open("session.tvt", "w") { |file| emulator.save(file) }
  # ```
  def save(io : IO) : Nil
    io.write(SAVE_MAGIC)
    io.write_bytes(SAVE_VERSION, IO::ByteFormat::LittleEndian)
    io.write_bytes(@terminal.cols, IO::ByteFormat::LittleEndian)
    io.write_bytes(@terminal.rows, IO::ByteFormat::LittleEndian)
    Compress::Zlib::Writer.open(io) { |zlib| capture(zlib, state: true, images: true) }
  end

  # Puts back the terminal `#save` wrote to *io*: resets the emulator and its
  # terminal, sizes the terminal as it was and reads the capture.
  #
  # ```
  # File.open("session.tvt") { |file| emulator.load(file) }
  # ```
  #
  # Raises `SaveError` when *io* does not hold what `#save` writes.
  def load(io : IO) : Nil
    magic = Bytes.new(SAVE_MAGIC.size)
    raise SaveError.new("not a saved terminal") unless io.read_fully?(magic) && magic == SAVE_MAGIC
    version = io.read_bytes(UInt16, IO::ByteFormat::LittleEndian)
    raise SaveError.new("saved in version #{version}, newer than #{SAVE_VERSION}") if version > SAVE_VERSION
    cols = io.read_bytes(Int32, IO::ByteFormat::LittleEndian)
    rows = io.read_bytes(Int32, IO::ByteFormat::LittleEndian)
    raise SaveError.new("size #{cols}x#{rows}") unless 0 < cols <= 4096 && 0 < rows <= 4096
    stream = Compress::Zlib::Reader.open(io, &.gets_to_end)
    reset
    @terminal.clear_history
    @terminal.resize(cols, rows)
    feed(stream)
  rescue e : IO::EOFError | Compress::Deflate::Error | Compress::Zlib::Error
    raise SaveError.new("cut short or damaged: #{e.message}")
  end
end
