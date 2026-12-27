# :nodoc:
#
# kitty's delta transfers (the rsync algorithm): the side that has an old
# copy of a file sends a signature of its blocks, the other side answers
# with a delta of operations that turn the old copy into the new file.
# Integers are little endian.
module VTUtil::FileTransfer::Delta
  # The signature header: version, checksum, strong and weak hash types
  # (all 0) and the block size.
  HEADER = 12
  # A block's signature: index (u64), weak hash (u32), strong hash (u64).
  BLOCK_SIGNATURE = 20
  # The block size of an empty file, and the largest.
  DEFAULT_BLOCK = 6 * 1024
  MAX_BLOCK     = 1024 * 1024
  # The most blocks a signature may name.
  MAX_BLOCKS = 1 << 22

  OP_BLOCK       = 0_u8
  OP_DATA        = 1_u8
  OP_HASH        = 2_u8
  OP_BLOCK_RANGE = 3_u8

  def self.block_size(file_size : Int64) : Int32
    return DEFAULT_BLOCK if file_size <= 0
    Math.min(Math.sqrt(file_size.to_f).round.to_i, MAX_BLOCK).clamp(1, MAX_BLOCK)
  end

  # The 128-bit checksum of a delta's `Hash` operation, high half first.
  def self.checksum_bytes(hash : {UInt64, UInt64}) : Bytes
    bytes = Bytes.new(16)
    IO::ByteFormat::BigEndian.encode(hash[0], bytes[0, 8])
    IO::ByteFormat::BigEndian.encode(hash[1], bytes[8, 8])
    bytes
  end

  # The rolling checksum of rsync over a window of a fixed length.
  struct Rolling
    getter value = 0_u32
    @alpha = 0_u32
    @beta = 0_u32
    @length = 0_u32
    @first = 0_u32

    def full(data : Bytes) : UInt32
      alpha = 0_u32
      beta = 0_u32
      @length = data.size.to_u32
      data.each_with_index do |b, i|
        alpha &+= b
        beta &+= (@length &- i) &* b
      end
      @first = data[0].to_u32
      @alpha = alpha & 0xffff
      @beta = beta & 0xffff
      @value = @alpha &+ (@beta << 16)
    end

    # Moves the window one byte on: *first* is its new first byte, *last*
    # its new last.
    def roll(first : UInt8, last : UInt8) : Nil
      @alpha = (@alpha &- @first &+ last) & 0xffff
      @beta = (@beta &- @length &* @first &+ @alpha) & 0xffff
      @value = @alpha &+ (@beta << 16)
      @first = first.to_u32
    end
  end

  # Writes the signature of a file, a block at a time.
  class Signer
    getter block_size : Int32
    getter? done = false
    @index = 0_u64
    @header = true

    def initialize(@io : IO, size : Int64)
      @block_size = Delta.block_size(size)
      @buf = Bytes.new(@block_size)
    end

    # Writes about *limit* bytes of the signature to *sink*; returns false
    # once it is all written.
    def write(sink : IO, limit : Int32) : Bool
      if @header
        @header = false
        8.times { sink.write_byte(0_u8) }
        sink.write_bytes(@block_size.to_u32, IO::ByteFormat::LittleEndian)
      end
      written = 0
      while written < limit
        n = read_rest
        if n == 0
          @done = true
          return false
        end
        block = @buf[0, n]
        sink.write_bytes(@index, IO::ByteFormat::LittleEndian)
        sink.write_bytes(Rolling.new.full(block), IO::ByteFormat::LittleEndian)
        sink.write_bytes(XXH3.hash64(block), IO::ByteFormat::LittleEndian)
        @index += 1
        written += BLOCK_SIGNATURE
      end
      true
    end

    private def read_rest : Int32
      n = 0
      while n < @buf.size && (got = @io.read(@buf + n)) > 0
        n += got
      end
      n
    end
  end

  # Turns a delta into the new file: blocks come from *source*, the old
  # copy, and everything goes to *output*.
  class Patcher
    @head = IO::Memory.new
    # Payload bytes of a `Data` operation still to come.
    @data_left = 0_u32
    @checksum = XXH3.new
    getter? verified = false

    def initialize(@source : IO::FileDescriptor, @output : IO, @block_size : Int32)
      @buf = Bytes.new(@block_size)
      @source_size = @source.info.size
    end

    # Applies *bytes*, the next part of the delta.
    def feed(bytes : Bytes) : Nil
      until bytes.empty?
        if @data_left > 0
          take = Math.min(@data_left, bytes.size).to_i
          emit(bytes[0, take])
          @data_left -= take
          bytes += take
          next
        end
        @head.write_byte(bytes[0])
        bytes += 1
        operation
      end
    end

    # Checks that the delta ended after its checksum.
    def finish : Nil
      raise Failure.new("EINVAL", "The delta ends inside an operation") unless @head.size == 0 && @data_left == 0
      raise Failure.new("EINVAL", "The delta has no checksum") unless @verified
    end

    # Carries sink the operation in `@head` once it is whole.
    private def operation : Nil
      head = @head.to_slice
      case head[0]
      when OP_BLOCK
        return if head.size < 9
        copy(le64(head, 1), 0_u32)
      when OP_BLOCK_RANGE
        return if head.size < 13
        copy(le64(head, 1), IO::ByteFormat::LittleEndian.decode(UInt32, head[9, 4]))
      when OP_DATA
        return if head.size < 5
        @data_left = IO::ByteFormat::LittleEndian.decode(UInt32, head[1, 4])
      when OP_HASH
        return if head.size < 3
        size = IO::ByteFormat::LittleEndian.decode(UInt16, head[1, 2])
        raise Failure.new("EINVAL", "The delta's checksum is #{size} bytes, not 16") unless size == 16
        return if head.size < 3 + size
        raise Failure.new("EINVAL", "The checksum after the delta does not match") unless head[3, 16] == Delta.checksum_bytes(@checksum.digest128)
        @verified = true
      else
        raise Failure.new("EINVAL", "The delta has an unknown operation #{head[0]}")
      end
      @head.clear
    end

    # Copies block *index* and the *more* after it from the old copy, up to
    # its end.
    private def copy(index : UInt64, more : UInt32) : Nil
      (0_u64..more.to_u64).each do |i|
        offset = (index &+ i).to_u128 * @block_size
        break if offset >= @source_size
        @source.pos = offset.to_i64
        n = 0
        while n < @buf.size && (got = @source.read(@buf + n)) > 0
          n += got
        end
        break if n == 0
        emit(@buf[0, n])
      end
    end

    private def emit(bytes : Bytes) : Nil
      raise Failure.new("EINVAL", "Data after the delta's checksum") if @verified
      @checksum.update(bytes)
      @output.write(bytes)
    end

    private def le64(bytes : Bytes, at : Int32) : UInt64
      IO::ByteFormat::LittleEndian.decode(UInt64, bytes[at, 8])
    end
  end

  # Reads a signature and writes the delta of a file against it, as
  # kitty's differ does.
  class Differ
    # How many blocks the window buffer holds.
    BUFFER_BLOCKS = 8

    getter? signed = false
    getter? finished = false
    @sig = IO::Memory.new
    @block_size = 0
    @blocks = {} of UInt32 => Array({UInt64, UInt64})
    @count = 0
    @buffer = Bytes.empty
    @length = 0
    @window_pos = 0
    @window_size = 0
    @data_pos = 0
    @data_size = 0
    @rolling = Rolling.new
    @checksum = XXH3.new
    # A `Block` or `BlockRange` held back to join the next block.
    @pending : {UInt64, UInt64}? = nil

    def initialize(@source : IO)
    end

    # Takes the next part of the signature; *last* ends it.
    def add_signature(bytes : Bytes, last : Bool) : Nil
      raise Failure.new("EINVAL", "Signature data after its end") if @signed
      @sig.write(bytes)
      if @block_size == 0 && @sig.size >= HEADER
        head = @sig.to_slice
        raise Failure.new("EINVAL", "Unknown signature format") unless head[0, 8].all?(&.zero?)
        size = IO::ByteFormat::LittleEndian.decode(UInt32, head[8, 4])
        raise Failure.new("EINVAL", "The signature's block size #{size} is sink of range") unless 0 < size <= MAX_BLOCK
        @block_size = size.to_i
        rest(HEADER)
      end
      take_blocks if @block_size > 0
      return unless last
      raise Failure.new("EINVAL", "The signature ends early") if @block_size == 0 || @sig.size > 0
      @signed = true
      @buffer = Bytes.new(@block_size * BUFFER_BLOCKS)
    end

    # Writes operations of the delta to *sink* until about *limit* bytes
    # went; returns false once the delta is whole.
    def write(sink : IO::Memory, limit : Int32) : Bool
      start = sink.pos
      until @finished || sink.pos - start >= limit
        step(sink)
      end
      flush_pending(sink) if @finished
      !@finished
    end

    private def take_blocks : Nil
      slice = @sig.to_slice
      at = 0
      while slice.size - at >= BLOCK_SIGNATURE
        raise Failure.new("EINVAL", "The signature has too many blocks") if (@count += 1) > MAX_BLOCKS
        index = IO::ByteFormat::LittleEndian.decode(UInt64, slice[at, 8])
        weak = IO::ByteFormat::LittleEndian.decode(UInt32, slice[at + 8, 4])
        strong = IO::ByteFormat::LittleEndian.decode(UInt64, slice[at + 12, 8])
        (@blocks[weak] ||= [] of {UInt64, UInt64}) << {index, strong}
        at += BLOCK_SIGNATURE
      end
      rest(at)
    end

    # Keeps the signature bytes from *at* on.
    private def rest(at : Int32) : Nil
      left = @sig.to_slice[at..].dup
      @sig.clear
      @sig.write(left)
    end

    # One move of the window: see https://rsync.samba.org/tech_report/node4.html.
    private def step(sink : IO) : Nil
      if @window_size > 0
        return finish(sink) unless valid?(@window_pos + @window_size, sink)
        @window_pos += 1
        @data_size += 1
        @rolling.roll(@buffer[@window_pos], @buffer[@window_pos + @window_size - 1])
      else
        return finish(sink) unless valid?(@window_pos + @block_size - 1, sink)
        @window_size = @block_size
        @rolling.full(@buffer[@window_pos, @window_size])
      end
      return unless candidates = @blocks[@rolling.value]?
      strong = XXH3.hash64(@buffer[@window_pos, @window_size])
      return unless found = candidates.find { |c| c[1] == strong }
      send_data(sink)
      block(sink, found[0])
      @window_pos += @window_size
      @data_pos = @window_pos
      @window_size = 0
    end

    # Makes sure byte *index* of the buffer holds file data, moving the
    # window to the buffer's start when it runs sink of room; false at the
    # file's end.
    private def valid?(index : Int32, sink : IO) : Bool
      return true if index < @length
      if index >= @buffer.size
        send_data(sink)
        distance = index - @window_pos
        keep = @length - @window_pos
        (@buffer + @window_pos).move_to(@buffer.to_unsafe, keep)
        @length = keep
        @window_pos = 0
        @data_pos = 0
        return valid?(distance, sink)
      end
      want = index - @length + 1
      got = 0
      while got < want && (n = @source.read(@buffer[@length + got, @buffer.size - @length - got])) > 0
        got += n
      end
      @checksum.update(@buffer[@length, got])
      @length += got
      got >= want
    end

    private def finish(sink : IO) : Nil
      send_data(sink)
      @data_pos = @window_pos
      @data_size = @length - @window_pos
      send_data(sink)
      flush_pending(sink)
      sink.write_byte(OP_HASH)
      sink.write_bytes(16_u16, IO::ByteFormat::LittleEndian)
      sink.write(Delta.checksum_bytes(@checksum.digest128))
      @finished = true
    end

    private def send_data(sink : IO) : Nil
      return if @data_size == 0
      flush_pending(sink)
      sink.write_byte(OP_DATA)
      sink.write_bytes(@data_size.to_u32, IO::ByteFormat::LittleEndian)
      sink.write(@buffer[@data_pos, @data_size])
      @data_pos += @data_size
      @data_size = 0
    end

    private def block(sink : IO, index : UInt64) : Nil
      if (p = @pending) && p[1] &+ 1 == index
        @pending = {p[0], index}
        return
      end
      flush_pending(sink)
      @pending = {index, index}
    end

    private def flush_pending(sink : IO) : Nil
      return unless p = @pending
      @pending = nil
      if p[0] == p[1]
        sink.write_byte(OP_BLOCK)
        sink.write_bytes(p[0], IO::ByteFormat::LittleEndian)
      else
        sink.write_byte(OP_BLOCK_RANGE)
        sink.write_bytes(p[0], IO::ByteFormat::LittleEndian)
        sink.write_bytes((p[1] - p[0]).to_u32, IO::ByteFormat::LittleEndian)
      end
    end
  end
end
