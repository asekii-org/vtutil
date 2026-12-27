require "../types"
require "../keys"

module VTUtil::Gestures
  # Modifiers that are lock state rather than held keys.
  LOCKS = Keys::LOCKS

  # Returns *mods* without the lock modifiers.
  def self.normalize(mods : Mods) : Mods
    mods & ~LOCKS
  end

  # A key: a `Key`, the code point of a text key, or with `#physical?` a
  # text key by its place on a US keyboard (`[KeyA]`, `[Slash]`).
  struct KeyId
    getter key : Key?
    getter code : Rune
    # Returns true for a key named by its place on the keyboard rather than
    # by the text it types.
    getter? physical : Bool = false

    # The W3C code names of the text keys, with the character each types on
    # a US keyboard.
    PHYSICAL = begin
      h = {} of String => Char
      ('a'..'z').each { |c| h["Key#{c.upcase}"] = c }
      ('0'..'9').each { |c| h["Digit#{c}"] = c }
      {"Minus" => '-', "Equal" => '=', "BracketLeft" => '[', "BracketRight" => ']', "Backslash" => '\\',
       "Semicolon" => ';', "Quote" => '\'', "Backquote" => '`', "Comma" => ',', "Period" => '.', "Slash" => '/',
       "Space" => ' '}.each { |k, v| h[k] = v }
      h
    end

    def initialize(@key : Key)
      @code = 0_u32
    end

    def initialize(char : Char)
      @key = nil
      @code = char.ord.to_u32
    end

    def initialize(@key : Key?, @code : Rune, @physical = false)
    end

    # Returns the key of *ev*.
    def self.of(ev : KeyEvent) : KeyId
      if key = ev.key
        new(key)
      else
        new(nil, ev.code)
      end
    end

    # Returns true for the modifier keys (`Key::LeftShift` to
    # `Key::ISOLevel5Shift`).
    def modifier? : Bool
      (key = @key) ? Keys::MODIFIER_KEYS.has_key?(key) : false
    end

    def to_s(io : IO) : Nil
      if @physical && (name = PHYSICAL.key_for?(@code.unsafe_chr))
        io << '[' << name << ']'
      elsif key = @key
        io << key
      elsif @code <= Char::MAX_CODEPOINT
        io << @code.unsafe_chr
      else
        io << @code
      end
    end
  end

  # A key with modifiers: a shortcut, or one step of a key sequence.
  #
  # `.parse` reads modifiers and a key joined by `+`: `ctrl+shift+t`,
  # `alt+f4`, `ctrl+plus`, `super+space`, `page_up`.
  record Combo, mods : Mods, key : KeyId

  struct Combo
    # Words that name a key `+` and blanks cannot write.
    NAMED = {"plus" => '+', "space" => ' '}

    # Words for keys besides the `Key` names.
    KEY_ALIASES = {"enter" => Key::Return}

    # Words for modifiers besides the `Mods` names.
    MOD_ALIASES = {"ctrl" => Mods::Control, "cmd" => Mods::Super, "command" => Mods::Super, "meta" => Mods::Super,
                   "win" => Mods::Super, "opt" => Mods::Alt, "option" => Mods::Alt}

    # Returns the combo written as *s*: modifier names (`Mods` names or
    # those of `MOD_ALIASES`) and a key (one character, a word of `NAMED`, a
    # `Key` name, or a text key by its place on a US keyboard as a W3C code
    # name in brackets: `[KeyA]`, `[Digit1]`, `[Slash]`), joined by `+`.
    # `enter` names `return` (`KEY_ALIASES`).
    #
    # Raises `ArgumentError` for an unknown modifier or key.
    def self.parse(s : String) : Combo
      parts = s.strip.split('+')
      raise ArgumentError.new("empty key: #{s.inspect}") if parts.last.empty?
      mods = Mods::None
      parts[0...-1].each do |name|
        mods |= MOD_ALIASES[name.downcase]? || Mods.parse?(name) ||
                raise ArgumentError.new("unknown modifier #{name.inspect} in #{s.inspect}")
      end
      new(mods, key_of(parts.last, s))
    end

    # Returns true for a printable code point without case, such as `0` or
    # `+`: shift typed it rather than capitalized it.
    private def self.caseless?(code : Rune) : Bool
      return false unless 0x20 < code <= Char::MAX_CODEPOINT
      char = code.unsafe_chr
      char.downcase == char && char.upcase == char
    end

    private def self.key_of(name : String, s : String) : KeyId
      return KeyId.new(name[0]) if name.size == 1
      if name.starts_with?('[') && name.ends_with?(']')
        code = name[1...-1]
        if char = KeyId::PHYSICAL[code]?
          return KeyId.new(nil, char.ord.to_u32, true)
        end
        return KeyId.new(key?(code.lchop("Arrow")) || raise ArgumentError.new("unknown physical key #{name.inspect} in #{s.inspect}"))
      end
      if char = NAMED[name.downcase]?
        return KeyId.new(char)
      end
      KeyId.new(key?(name) || raise ArgumentError.new("unknown key #{name.inspect} in #{s.inspect}"))
    end

    private def self.key?(name : String) : Key?
      KEY_ALIASES[name.downcase]? || Key.parse?(name)
    end

    # Yields the combos *ev* matches, most specific first: its key with its
    # modifiers, its shifted symbol without shift (`ctrl+plus` for
    # ctrl+shift+=, `ctrl+0` for ctrl+shift+à on a French layout), its key
    # in the base layout (`ctrl+c` on a Cyrillic layout), and its place on
    # the keyboard (`ctrl+[KeyC]`).
    def self.each_of(ev : KeyEvent, & : Combo ->) : Nil
      mods = Gestures.normalize(ev.mods)
      yield new(mods, KeyId.of(ev))
      return unless ev.key.nil?
      if mods.shift? && ev.shifted != 0 && ev.shifted != ev.code
        yield new(mods & ~Mods::Shift, KeyId.new(nil, ev.shifted))
      elsif mods.shift? && caseless?(ev.code)
        # The code is the symbol shift typed, as hosts that know no
        # unshifted symbol report it: shift was spent on it.
        yield new(mods & ~Mods::Shift, KeyId.new(nil, ev.code))
      end
      if ev.base != 0 && ev.base != ev.code
        yield new(mods, KeyId.new(nil, ev.base))
      end
      place = ev.base != 0 ? ev.base : ev.code
      if place <= Char::MAX_CODEPOINT && KeyId::PHYSICAL.has_value?(place.unsafe_chr)
        yield new(mods, KeyId.new(nil, place, true))
      end
    end

    # Returns the combo as a binding writes it, in lowercase: `ctrl+e`,
    # `shift+tab`, `delete`, `page_up`, `ctrl+plus`. `.parse` reads it
    # back as this combo. `#to_s` differs only in capitalizing key names
    # (`Delete`, `PageUp`).
    def binding : String
      String.build { |io| write(io, true) }
    end

    def to_s(io : IO) : Nil
      write(io, false)
    end

    private def write(io : IO, binding : Bool) : Nil
      {Mods::Control, Mods::Alt, Mods::Shift, Mods::Super, Mods::Hyper, Mods::Level3}.each do |m|
        io << (m.control? ? "ctrl" : m.to_s.downcase) << '+' if @mods.includes?(m)
      end
      if (key = @key.key) && binding
        io << key.to_s.underscore
      elsif @key.key.nil? && !@key.physical? && (word = NAMED.key_for?(@key.code.unsafe_chr))
        io << word
      else
        io << @key
      end
    end
  end

  # Returns the combos of the key sequence *keys*: steps separated by
  # blanks or joined by `>` (`ctrl+b c`, `ctrl+b>c`). A `>` right after a
  # `+`, or alone, is the key `>`.
  #
  # Raises `ArgumentError` when a step does not parse (`Combo.parse`).
  def self.steps(keys : String) : Array(Combo)
    keys.split(STEP).reject(&.empty?).map { |s| Combo.parse(s) }
  end

  # Returns *keys* in the form bindings store: each step as
  # `Combo#binding` writes it, separated by blanks.
  def self.canonical(keys : String) : String
    steps(keys).join(' ', &.binding)
  end

  private STEP = /\s+|(?<=[^\s+>])>(?=\S)/
end
