class VTUtil::Terminal
  # Returns how a selection grows from where it started.
  enum SelectionKind
    # Character by character.
    Chars
    # Whole words.
    Words
    # Whole lines, wrapped lines as one.
    Lines
    # A rectangle of columns.
    Block
  end

  @sel_anchor : Pin? = nil
  @sel_head : Pin? = nil
  @sel_kind = SelectionKind::Chars
  @sel_list : PageList? = nil
  # The text of the selected rows that were on the screen when last looked at,
  # by their distance from the first selected row, and the `#generation` then;
  # nil takes it anew.
  @sel_seen : Hash(Int32, UInt64)? = nil
  @sel_generation = 0_u64

  # Starts a selection of *kind* at column *col*, row *row* of the view, which
  # `#extend_selection` grows. It stays on its text when that scrolls and goes
  # when that changes.
  #
  # ```
  # term.select(0, 0)
  # term.extend_selection(4, 2)
  # term.selected_text
  # ```
  def select(col : Int32, row : Int32, kind : SelectionKind = SelectionKind::Chars) : Nil
    clear_selection
    list = shown_screen.list
    ref = view_ref(row)
    col = col.clamp(0, list.cols - 1)
    @sel_list = list
    @sel_kind = kind
    @sel_anchor = list.track(Pin.new(ref.page, ref.row, col))
    @sel_head = list.track(Pin.new(ref.page, ref.row, col))
    damage
    check_selection
  end

  # Moves the selection's end to column *col*, row *row* of the view
  # (rows past either edge are clamped).
  def extend_selection(col : Int32, row : Int32) : Nil
    return unless (head = @sel_head) && (list = @sel_list)
    return unless list.same?(shown_screen.list)
    ref = view_ref(row.clamp(0, list.rows - 1))
    head.page = ref.page
    head.row = ref.row
    head.col = col.clamp(0, list.cols - 1)
    @sel_seen = nil
    damage
    check_selection
  end

  # Selects the whole history and screen.
  def select_all : Nil
    clear_selection
    list = shown_screen.list
    first = list.at(list.first_shown)
    last = list[list.rows - 1]
    @sel_list = list
    @sel_kind = SelectionKind::Chars
    @sel_anchor = list.track(Pin.new(first.page, first.row, 0))
    @sel_head = list.track(Pin.new(last.page, last.row, list.cols - 1))
    damage
    check_selection
  end

  # Removes the selection; the text stays.
  def clear_selection : Nil
    if list = @sel_list
      @sel_anchor.try { |p| list.untrack(p) }
      @sel_head.try { |p| list.untrack(p) }
      damage
    end
    @sel_anchor = @sel_head = nil
    @sel_list = nil
    @sel_seen = nil
  end

  def selection? : Bool
    check_selection
    !@sel_anchor.nil?
  end

  # Clears the selection when its text changed since the last look: only rows
  # on the screen can.
  private def check_selection : Nil
    return if @sel_list.nil? || (@sel_seen && @sel_generation == @generation)
    return unless range = selection_range
    list, first, _, last, _ = range
    seen = {} of Int32 => UInt64
    (Math.max(first, list.active_top)..last).each { |i| seen[i - first] = row_digest(range, i) }
    if old = @sel_seen
      # Rows that scrolled off since still hold what they did.
      changed = old.any? { |row, digest| first + row > last || row_digest(range, first + row) != digest }
      return clear_selection if changed
    end
    @sel_seen = seen
    @sel_generation = @generation
  end

  private def row_digest(range : {PageList, Int32, Int32, Int32, Int32}, i : Int32) : UInt64
    from, to = row_span(range, i)
    row_slice(range[0].at(i), from, to, trim: false).hash
  end

  # Returns the selected text, nil without a selection. Wrapped rows join
  # without a line break; trailing blanks of each row are dropped.
  def selected_text : String?
    check_selection
    return nil unless range = selection_range
    list, i0, c0, i1, c1 = range
    return text_between(list, list.at(i0), c0, list.at(i1), c1) unless @sel_kind.block?
    (i0..i1).join('\n') do |i|
      from, to = row_span(range, i)
      row_slice(list.at(i), from, to)
    end
  end

  # :nodoc:
  # The selected columns of *ref* (a row of the view), nil when none.
  def selection_span(ref : Ref) : {Int32, Int32}?
    return nil unless range = selection_range
    i = range[0].index(ref)
    row_span(range, i) if range[1] <= i <= range[3]
  end

  # The selected columns of row index *i* of *range*. A block covers the same
  # place on every row, so half as many columns where they are double width.
  private def row_span(range : {PageList, Int32, Int32, Int32, Int32}, i : Int32) : {Int32, Int32}
    list, i0, c0, i1, c1 = range
    if @sel_kind.block?
      return double?(list.at(i)) ? {c0 // 2, c1 // 2} : {c0, c1}
    end
    {i == i0 ? c0 : 0, i == i1 ? c1 : list.cols - 1}
  end

  private def double?(ref : Ref) : Bool
    !(ref.flags & RowFlags::SIZE).none?
  end

  # The list and the first and last row index and column of the
  # selection, grown to its kind.
  private def selection_range : {PageList, Int32, Int32, Int32, Int32}?
    return nil unless (a = @sel_anchor) && (h = @sel_head) && (list = @sel_list)
    return nil unless list.same?(shown_screen.list)
    ai = list.index(a.ref)
    hi = list.index(h.ref)
    ac = a.col
    hc = h.col
    if @sel_kind.block?
      # In columns of single width rows; a column of a double width one is two.
      aw = double?(a.ref) ? 2 : 1
      hw = double?(h.ref) ? 2 : 1
      return {list, Math.min(ai, hi), Math.min(ac * aw, hc * hw), Math.max(ai, hi),
              Math.max(ac * aw + aw - 1, hc * hw + hw - 1)}
    end
    if {hi, hc} < {ai, ac}
      ai, hi = hi, ai
      ac, hc = hc, ac
    end
    case @sel_kind
    when .words?
      ac = word_edge(list.at(ai), ac, -1)
      hc = word_edge(list.at(hi), hc, 1)
    when .lines?
      ref = list.at(ai)
      while ref.flags.continued? && (prev = list.offset(ref, -1))
        ref = prev
      end
      ai = list.index(ref)
      ref = list.at(hi)
      while ref.flags.wrapped? && (nxt = list.offset(ref, 1))
        ref = nxt
      end
      hi = list.index(ref)
      ac = 0
      hc = list.cols - 1
    end
    {list, ai, ac, hi, hc}
  end

  # The first (*dir* -1) or last (*dir* 1) column of the word at *col*.
  private def word_edge(ref : Ref, col : Int32, dir : Int32) : Int32
    return col unless word_char?(ref, col)
    while 0 <= col + dir < ref.page.cols && word_char?(ref, col + dir)
      col += dir
    end
    col
  end

  private def word_char?(ref : Ref, col : Int32) : Bool
    cell = ref[col]
    return word_char?(ref, col - 1) if cell.width.tail? && col > 0
    return false if cell.blank?
    return true if cell.cluster?
    ch = cell.rune.unsafe_chr
    ch.alphanumeric? || @options.word_chars.includes?(ch)
  end

  # :nodoc:
  # The row at row *y* of the view.
  def view_ref(y : Int32) : Ref
    list = shown_screen.list
    if pin = @view
      list.offset(pin.ref, y) || list[list.rows - 1]
    else
      list[y.clamp(0, list.rows - 1)]
    end
  end
end
