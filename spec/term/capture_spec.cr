require "spec"
require "../../src/vtutil/term"

private alias Terminal = VTUtil::Terminal

describe Terminal do
  describe "#html" do
    it "writes styles, escaped text and hyperlinks" do
      term = Terminal.new(8, 1)
      term.write("a<", Terminal::Pen.new(fg: "#010203", bold: true))
      term.link = "http://x?a&b"
      term.write("b")
      term.link = nil
      html = term.html
      html.should start_with %(<pre style="color:)
      html.should contain %(color:#010203;font-weight:bold;">a&lt;</span>)
      html.should contain %(<a href="http://x?a&amp;b"><span style="color:)
      html.should end_with "</pre>"
    end

    it "writes the history unless told not to, one line per row" do
      term = Terminal.new(5, 2)
      term.write("one\ntwo\nthree")
      term.html.count('\n').should eq 2
      term.html(history: false).should_not contain "one"
      io = IO::Memory.new
      term.html(io)
      io.to_s.should eq term.html
    end
  end
end
