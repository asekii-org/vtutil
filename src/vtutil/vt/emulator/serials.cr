class VTUtil::Emulator
  # Serials of key and mouse reports go up to this and start again at 1.
  private SERIAL_MAX = 2147483647

  # The largest step between two serials.
  private SERIAL_STEP = 1024

  # How many serials of presses a program may still name, and for how long.
  private SERIALS_KEPT  = 16
  private SERIAL_WINDOW = 5.seconds

  # The last serial, and the serials of recent key presses and mouse button
  # presses and releases with when they went out, the oldest first. Serials
  # start and step at random, so a program cannot name input it was not sent.
  @serial : Int32 = Random::Secure.rand(1..SERIAL_MAX // 2)
  @input_serials = Deque({Int32, Time::Instant}).new

  # Returns the serial of the next key or mouse report; *input* keeps it for
  # `#take_serial?`, for key presses and mouse button presses and releases.
  private def next_serial(input : Bool = false) : Int32
    serial = @serial.to_i64 + Random::Secure.rand(1..SERIAL_STEP)
    serial -= SERIAL_MAX if serial > SERIAL_MAX
    @serial = serial.to_i32
    if input
      @input_serials.shift if @input_serials.size >= SERIALS_KEPT
      @input_serials << {@serial, Time.instant}
    end
    @serial
  end

  # Returns whether *serial* is that of input reported recently, and uses it
  # up with those before it. An unknown serial forgets them all.
  private def take_serial?(serial : Int64) : Bool
    unless index = @input_serials.index { |(kept, _)| kept == serial }
      @input_serials.clear
      return false
    end
    at = @input_serials[index][1]
    (index + 1).times { @input_serials.shift }
    Time.instant - at <= SERIAL_WINDOW
  end
end
