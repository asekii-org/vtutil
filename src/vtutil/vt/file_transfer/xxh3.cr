# :nodoc:
#
# XXH3 hashes with the default secret and seed 0
# (https://github.com/Cyan4973/xxHash/blob/dev/doc/xxhash_spec.md), the
# hashes of kitty's delta file transfers: 64 bits for blocks, 128 bits
# for whole files.
class VTUtil::FileTransfer::XXH3
  private PRIME32_1 =         0x9E3779B1_u64
  private PRIME32_2 =         0x85EBCA77_u64
  private PRIME32_3 =         0xC2B2AE3D_u64
  private PRIME64_1 = 0x9E3779B185EBCA87_u64
  private PRIME64_2 = 0xC2B2AE3D27D4EB4F_u64
  private PRIME64_3 = 0x165667B19E3779F9_u64
  private PRIME64_4 = 0x85EBCA77C2B2AE63_u64
  private PRIME64_5 = 0x27D4EB2F165667C5_u64
  private PRIME_MX1 = 0x165667919E3779F9_u64
  private PRIME_MX2 = 0x9FB21C651E98DF25_u64

  private SECRET = Bytes[
    0xb8, 0xfe, 0x6c, 0x39, 0x23, 0xa4, 0x4b, 0xbe, 0x7c, 0x01, 0x81, 0x2c, 0xf7, 0x21, 0xad, 0x1c,
    0xde, 0xd4, 0x6d, 0xe9, 0x83, 0x90, 0x97, 0xdb, 0x72, 0x40, 0xa4, 0xa4, 0xb7, 0xb3, 0x67, 0x1f,
    0xcb, 0x79, 0xe6, 0x4e, 0xcc, 0xc0, 0xe5, 0x78, 0x82, 0x5a, 0xd0, 0x7d, 0xcc, 0xff, 0x72, 0x21,
    0xb8, 0x08, 0x46, 0x74, 0xf7, 0x43, 0x24, 0x8e, 0xe0, 0x35, 0x90, 0xe6, 0x81, 0x3a, 0x26, 0x4c,
    0x3c, 0x28, 0x52, 0xbb, 0x91, 0xc3, 0x00, 0xcb, 0x88, 0xd0, 0x65, 0x8b, 0x1b, 0x53, 0x2e, 0xa3,
    0x71, 0x64, 0x48, 0x97, 0xa2, 0x0d, 0xf9, 0x4e, 0x38, 0x19, 0xef, 0x46, 0xa9, 0xde, 0xac, 0xd8,
    0xa8, 0xfa, 0x76, 0x3f, 0xe3, 0x9c, 0x34, 0x3f, 0xf9, 0xdc, 0xbb, 0xc7, 0xc7, 0x0b, 0x4f, 0x1d,
    0x8a, 0x51, 0xe0, 0x4b, 0xcd, 0xb4, 0x59, 0x31, 0xc8, 0x9f, 0x7e, 0xc9, 0xd9, 0x78, 0x73, 0x64,
    0xea, 0xc5, 0xac, 0x83, 0x34, 0xd3, 0xeb, 0xc3, 0xc5, 0x81, 0xa0, 0xff, 0xfa, 0x13, 0x63, 0xeb,
    0x17, 0x0d, 0xdd, 0x51, 0xb7, 0xf0, 0xda, 0x49, 0xd3, 0x16, 0x55, 0x26, 0x29, 0xd4, 0x68, 0x9e,
    0x2b, 0x16, 0xbe, 0x58, 0x7d, 0x47, 0xa1, 0xfc, 0x8f, 0xf8, 0xb8, 0xd1, 0x7a, 0xd0, 0x31, 0xce,
    0x45, 0xcb, 0x3a, 0x8f, 0x95, 0x16, 0x04, 0x28, 0xaf, 0xd7, 0xfb, 0xca, 0xbb, 0x4b, 0x40, 0x7e,
  ]

  private STRIPE  = 64
  private STRIPES = (SECRET.size - STRIPE) // 8 # stripes in a block
  private MIDSIZE = 240

  # Returns the 64-bit hash of *data*.
  def self.hash64(data : Bytes) : UInt64
    new.update(data).digest64
  end

  # Returns the 128-bit hash of *data*, high half first.
  def self.hash128(data : Bytes) : {UInt64, UInt64}
    new.update(data).digest128
  end

  @acc : Slice(UInt64) = Slice[PRIME32_3, PRIME64_1, PRIME64_2, PRIME64_3, PRIME64_4, PRIME32_2, PRIME64_5, PRIME32_1]
  @total = 0_u64
  # Input not yet taken into the accumulators: all of it up to `MIDSIZE`
  # bytes, then at most a stripe; the last stripe is always kept.
  @pending = Bytes.new(MIDSIZE + STRIPE)
  @size = 0
  # The last stripe taken, for a last stripe that starts in it.
  @last = Bytes.new(STRIPE)
  @stripes = 0

  # Hashes *data* after what came before.
  def update(data : Bytes) : self
    @total &+= data.size
    until data.empty?
      take = Math.min(data.size, @pending.size - @size)
      data[0, take].copy_to(@pending + @size)
      @size += take
      data += take
      consume if @total > MIDSIZE
    end
    self
  end

  # Returns the 64-bit hash of everything so far.
  def digest64 : UInt64
    return short64(@pending[0, @size]) if @total <= MIDSIZE
    acc = finish
    merge(acc, 11, @total &* PRIME64_1)
  end

  # Returns the 128-bit hash of everything so far, high half first.
  def digest128 : {UInt64, UInt64}
    return short128(@pending[0, @size]) if @total <= MIDSIZE
    acc = finish
    lo = merge(acc, 11, @total &* PRIME64_1)
    hi = merge(acc, SECRET.size - STRIPE - 11, ~(@total &* PRIME64_2))
    {hi, lo}
  end

  # Takes every stripe but the last into the accumulators.
  private def consume : Nil
    at = 0
    while @size - at > STRIPE
      stripe(@acc, @pending + at)
      at += STRIPE
    end
    return if at == 0
    (@pending + (at - STRIPE)).copy_to(@last.to_unsafe, STRIPE)
    (@pending + at).move_to(@pending.to_unsafe, @size - at)
    @size -= at
  end

  private def stripe(acc : Slice(UInt64), input : Bytes) : Nil
    accumulate(acc, input, @stripes * 8)
    @stripes += 1
    if @stripes == STRIPES
      scramble(acc)
      @stripes = 0
    end
  end

  # The accumulators with the last stripe: the last 64 bytes of the input.
  private def finish : Slice(UInt64)
    acc = @acc.dup
    last = Bytes.new(STRIPE)
    if @size >= STRIPE
      (@pending + (@size - STRIPE)).copy_to(last.to_unsafe, STRIPE)
    else
      (@last + @size).copy_to(last.to_unsafe, STRIPE - @size)
      @pending.copy_to(last.to_unsafe + STRIPE - @size, @size)
    end
    accumulate(acc, last, SECRET.size - STRIPE - 7)
    acc
  end

  private def accumulate(acc : Slice(UInt64), input : Bytes, secret : Int32) : Nil
    8.times do |i|
      value = le64(input, 8 * i)
      key = value ^ le64(SECRET, secret + 8 * i)
      acc[i ^ 1] &+= value
      acc[i] &+= (key & 0xffffffff_u64) &* (key >> 32)
    end
  end

  private def scramble(acc : Slice(UInt64)) : Nil
    8.times do |i|
      a = acc[i]
      a ^= a >> 47
      a ^= le64(SECRET, SECRET.size - STRIPE + 8 * i)
      acc[i] = a &* PRIME32_1
    end
  end

  private def merge(acc : Slice(UInt64), secret : Int32, start : UInt64) : UInt64
    result = start
    4.times do |i|
      result &+= fold(acc[2 * i] ^ le64(SECRET, secret + 16 * i), acc[2 * i + 1] ^ le64(SECRET, secret + 16 * i + 8))
    end
    avalanche(result)
  end

  # ---- inputs of at most 240 bytes

  private def short64(input : Bytes) : UInt64
    len = input.size.to_u64
    case input.size
    when 0
      xxh64_avalanche(le64(SECRET, 56) ^ le64(SECRET, 64))
    when 1..3
      combined = (input[0].to_u64 << 16) | (input[input.size >> 1].to_u64 << 24) | input[-1].to_u64 | (len << 8)
      xxh64_avalanche(combined ^ (le32(SECRET, 0) ^ le32(SECRET, 4)))
    when 4..8
      bitflip = le64(SECRET, 8) ^ le64(SECRET, 16)
      keyed = (le32(input, input.size - 4) &+ (le32(input, 0) << 32)) ^ bitflip
      rrmxmx(keyed, len)
    when 9..16
      lo = le64(input, 0) ^ (le64(SECRET, 24) ^ le64(SECRET, 32))
      hi = le64(input, input.size - 8) ^ (le64(SECRET, 40) ^ le64(SECRET, 48))
      avalanche(len &+ lo.byte_swap &+ hi &+ fold(lo, hi))
    when 17..128
      acc = len &* PRIME64_1
      rounds = (input.size - 1) // 32
      rounds.downto(0) do |i|
        acc &+= mix16(input, 16 * i, 32 * i)
        acc &+= mix16(input, input.size - 16 * (i + 1), 32 * i + 16)
      end
      avalanche(acc)
    else
      acc = len &* PRIME64_1
      8.times { |i| acc &+= mix16(input, 16 * i, 16 * i) }
      acc = avalanche(acc)
      (8...input.size // 16).each { |i| acc &+= mix16(input, 16 * i, 16 * (i - 8) + 3) }
      acc &+= mix16(input, input.size - 16, 136 - 17)
      avalanche(acc)
    end
  end

  private def short128(input : Bytes) : {UInt64, UInt64}
    len = input.size.to_u64
    case input.size
    when 0
      {xxh64_avalanche(le64(SECRET, 80) ^ le64(SECRET, 88)), xxh64_avalanche(le64(SECRET, 64) ^ le64(SECRET, 72))}
    when 1..3
      lo = ((input[0].to_u32 << 16) | (input[input.size >> 1].to_u32 << 24) | input[-1].to_u32 | (len.to_u32 << 8))
      hi = lo.byte_swap.rotate_left(13)
      {xxh64_avalanche(hi.to_u64 ^ (le32(SECRET, 8) ^ le32(SECRET, 12))),
       xxh64_avalanche(lo.to_u64 ^ (le32(SECRET, 0) ^ le32(SECRET, 4)))}
    when 4..8
      keyed = (le32(input, 0) &+ (le32(input, input.size - 4) << 32)) ^ (le64(SECRET, 16) ^ le64(SECRET, 24))
      lo, hi = mul128(keyed, PRIME64_1 &+ (len << 2))
      hi &+= lo << 1
      lo ^= hi >> 3
      lo ^= lo >> 35
      lo &*= PRIME_MX2
      lo ^= lo >> 28
      {avalanche(hi), lo}
    when 9..16
      input_lo = le64(input, 0)
      input_hi = le64(input, input.size - 8)
      lo, hi = mul128(input_lo ^ input_hi ^ (le64(SECRET, 32) ^ le64(SECRET, 40)), PRIME64_1)
      lo &+= (len &- 1) << 54
      input_hi ^= le64(SECRET, 48) ^ le64(SECRET, 56)
      hi &+= input_hi &+ (input_hi & 0xffffffff_u64) &* (PRIME32_2 &- 1)
      lo ^= hi.byte_swap
      lo2, hi2 = mul128(lo, PRIME64_2)
      hi2 &+= hi &* PRIME64_2
      {avalanche(hi2), avalanche(lo2)}
    when 17..128
      acc = {len &* PRIME64_1, 0_u64}
      ((input.size - 1) // 32).downto(0) do |i|
        acc = mix32(acc, input, 16 * i, input.size - 16 * (i + 1), 32 * i, 0_u64)
      end
      end128(acc, len)
    else
      acc = {len &* PRIME64_1, 0_u64}
      4.times { |i| acc = mix32(acc, input, 32 * i, 32 * i + 16, 32 * i, 0_u64) }
      acc = {avalanche(acc[0]), avalanche(acc[1])}
      (4...input.size // 32).each do |i|
        acc = mix32(acc, input, 32 * i, 32 * i + 16, 3 + 32 * (i - 4), 0_u64)
      end
      acc = mix32(acc, input, input.size - 16, input.size - 32, 136 - 17 - 16, 0_u64)
      end128(acc, len)
    end
  end

  private def end128(acc : {UInt64, UInt64}, len : UInt64) : {UInt64, UInt64}
    lo = acc[0] &+ acc[1]
    hi = (acc[0] &* PRIME64_1) &+ (acc[1] &* PRIME64_4) &+ (len &* PRIME64_2)
    {0_u64 &- avalanche(hi), avalanche(lo)}
  end

  private def mix16(input : Bytes, at : Int32, secret : Int32) : UInt64
    fold(le64(input, at) ^ le64(SECRET, secret), le64(input, at + 8) ^ le64(SECRET, secret + 8))
  end

  # Takes 16 bytes at *a* into the low half and 16 at *b* into the high.
  private def mix32(acc : {UInt64, UInt64}, input : Bytes, a : Int32, b : Int32, secret : Int32, seed : UInt64) : {UInt64, UInt64}
    lo = acc[0] &+ mix16(input, a, secret)
    lo ^= le64(input, b) &+ le64(input, b + 8)
    hi = acc[1] &+ mix16(input, b, secret + 16)
    hi ^= le64(input, a) &+ le64(input, a + 8)
    {lo, hi}
  end

  # ---- arithmetic

  private def mul128(a : UInt64, b : UInt64) : {UInt64, UInt64}
    product = a.to_u128 &* b.to_u128
    {product.to_u64!, (product >> 64).to_u64!}
  end

  private def fold(a : UInt64, b : UInt64) : UInt64
    lo, hi = mul128(a, b)
    lo ^ hi
  end

  private def avalanche(h : UInt64) : UInt64
    h ^= h >> 37
    h &*= PRIME_MX1
    h ^ (h >> 32)
  end

  private def xxh64_avalanche(h : UInt64) : UInt64
    h ^= h >> 33
    h &*= PRIME64_2
    h ^= h >> 29
    h &*= PRIME64_3
    h ^ (h >> 32)
  end

  private def rrmxmx(h : UInt64, len : UInt64) : UInt64
    h ^= h.rotate_left(49) ^ h.rotate_left(24)
    h &*= PRIME_MX2
    h ^= (h >> 35) &+ len
    h &*= PRIME_MX2
    h ^ (h >> 28)
  end

  private def le64(bytes : Bytes, at : Int32) : UInt64
    IO::ByteFormat::LittleEndian.decode(UInt64, bytes[at, 8])
  end

  private def le32(bytes : Bytes, at : Int32) : UInt64
    IO::ByteFormat::LittleEndian.decode(UInt32, bytes[at, 4]).to_u64
  end
end
