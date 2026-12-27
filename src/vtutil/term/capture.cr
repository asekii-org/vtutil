require "html"

module VTUtil
  class Terminal
    # Returns the screen in use as a `<pre>` element, with the history above
    # it unless *history* is false: colors and attributes as inline styles,
    # hyperlinks as `<a>` elements, one line per row.
    #
    # ```
    # term.write("hi", Pen.new(fg: 1, bold: true))
    # File.write("screen.html", term.html)
    # ```
    def html(history : Bool = true) : String
      String.build { |io| html(io, history) }
    end

    # :ditto:
    def html(io : IO, history : Bool = true) : Nil
      list = main.list
      first = history ? list.first_shown : list.active_top
      io << %(<pre style="color:) << Palette.to_hex(colors[Palette::FOREGROUND])
      io << ";background-color:" << Palette.to_hex(colors[Palette::BACKGROUND]) << %(">)
      (first...list.active_top + rows).each do |i|
        io << '\n' unless i == first
        html_row(io, list.at(i))
      end
      io << "</pre>"
    end

    # :nodoc:
    # The columns of *ref*: half for double width or height rows.
    def row_width(ref : Ref) : Int32
      cols = ref.page.cols
      (ref.flags & RowFlags::SIZE).none? ? cols : Math.max(cols // 2, 1)
    end

    # Writes the cells of *ref* as runs of one style and hyperlink.
    private def html_row(io : IO, ref : Ref) : Nil
      page = ref.page
      style = Style::DEFAULT
      link = nil
      open = false
      row_width(ref).times do |x|
        cell = ref[x]
        next if cell.width.tail?
        next unless page.text_head?(ref.row, x)
        s = page.styles[cell.style]
        l = cell.link == 0 ? nil : page.links[cell.link]
        if !open || s != style || l != link
          io << "</span>" if open
          io << "</a>" if link && link != l
          io << %(<a href=") << HTML.escape(l.uri) << %(">) if l && l != link
          io << %(<span style=") << html_style(s) << %(">)
          style, link, open = s, l, true
        end
        if text = page.cluster(ref.row, x)
          HTML.escape(text, io)
        elsif cell.blank? || Terminal.placeholder?(cell.rune)
          io << ' '
        else
          HTML.escape(cell.rune.unsafe_chr.to_s, io)
        end
      end
      io << "</span>" if open
      io << "</a>" if link
    end

    # The inline CSS of *style* with the terminal's colors.
    private def html_style(style : Style) : String
      a = style.attr
      fg = html_rgb(style.fg)
      bg = html_rgb(style.bg)
      fg, bg = bg, fg if a.reverse?
      String.build do |io|
        io << "color:" << Palette.to_hex(fg) << ';'
        io << "background-color:" << Palette.to_hex(bg) << ';' if a.reverse? || style.bg != Palette::BACKGROUND
        io << "font-weight:bold;" if a.bold?
        io << "opacity:0.5;" if a.faint?
        io << "font-style:italic;" if a.italic?
        io << "visibility:hidden;" if a.invisible?
        lines = [] of String
        lines << "underline" unless a.underline_style.none?
        lines << "line-through" if a.struck?
        lines << "overline" if style.overline
        lines << "blink" if a.blink?
        unless lines.empty?
          io << "text-decoration-line:" << lines.join(' ') << ';'
          io << "text-decoration-style:" << UNDERLINE_CSS[a.underline_style.value] << ';' unless a.underline_style.none?
          io << "text-decoration-color:" << Palette.to_hex(html_rgb(style.ul)) << ';' unless style.ul == Palette::UNSET
        end
      end
    end

    # The CSS `text-decoration-style` of each `UnderlineStyle`.
    private UNDERLINE_CSS = {"solid", "solid", "double", "wavy", "dotted", "dashed"}

    # The RGB of color *c*, a palette index or a true color.
    private def html_rgb(c : UInt32) : Palette::RGB
      TrueColor.true?(c) ? Palette.unpack(c) : colors[c]
    end
  end
end
