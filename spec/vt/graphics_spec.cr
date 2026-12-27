require "./spec_helper"
require "base64"
require "compress/zlib"

private def rgb(w, h) : String
  Base64.strict_encode(Bytes.new(w * h * 3, 0x80_u8))
end

describe VTUtil::Emulator do
  describe "kitty graphics" do
    it "transmits, places and answers" do
      t = term(20, 10)
      t.cell_pixels = {10, 20}
      reply(t, "\e_Ga=T,f=24,s=30,v=40,i=5;#{rgb(30, 40)}\e\\").should eq "\e_Gi=5;OK\e\\"
      p = t.placements.first
      {p.cols, p.rows, p.image.width}.should eq({3, 2, 30})
      t.cursor.should eq({3, 1})
    end

    it "takes chunked data and keeps quiet when asked" do
      t = term(20, 10)
      data = rgb(4, 4)
      reply(t, "\e_Ga=t,f=24,s=4,v=4,i=2,m=1;#{data[0, 32]}\e\\\e_Gm=0;#{data[32..]}\e\\").should eq "\e_Gi=2;OK\e\\"
      t.kitty_image(2).not_nil!.width.should eq 4
      reply(t, "\e_Ga=p,i=2,q=1,c=5,r=2\e\\").should eq ""
      t.placements.first.cols.should eq 5
    end

    it "answers queries and errors" do
      t = term
      reply(t, "\e_Ga=q,i=31,f=24,s=1,v=1;#{rgb(1, 1)}\e\\").should eq "\e_Gi=31;OK\e\\"
      t.kitty_image(31).should be_nil
      reply(t, "\e_Ga=p,i=99\e\\").should start_with "\e_Gi=99;ENOENT"
      reply(t, "\e_Ga=T,f=24,i=3;AAAA\e\\").should start_with "\e_Gi=3;EINVAL"
      reply(t, "\e_Ga=T,i=3,f=24,s=1,v=1;!!\e\\").should eq "\e_Gi=3;EINVAL:bad base64 data\e\\"
      reply(t, "\e_Gi=3,a=T,s=x\e\\").should eq "\e_Gi=3;EINVAL:malformed command\e\\"
    end

    it "decodes PNG and zlib data" do
      t = term
      png = VTUtil::PNG.encode(Bytes.new(2 * 2 * 4, 0xff_u8), 2, 2)
      reply(t, "\e_Ga=t,f=100,i=4;#{Base64.strict_encode(png)}\e\\").should eq "\e_Gi=4;OK\e\\"
      t.kitty_image(4).not_nil!.width.should eq 2
      io = IO::Memory.new
      Compress::Zlib::Writer.open(io) { |z| z.write(Bytes.new(3, 9_u8)) }
      reply(t, "\e_Ga=t,f=24,s=1,v=1,o=z,i=6;#{Base64.strict_encode(io.to_slice)}\e\\").should eq "\e_Gi=6;OK\e\\"
      t.kitty_image(6).not_nil!.pixels.should eq Bytes[9, 9, 9, 255]
    end

    it "reads files and deletes temporary ones" do
      t = term
      path = File.tempname("tty-graphics-protocol", ".rgb")
      File.write(path, Bytes.new(2 * 1 * 3, 7_u8))
      reply(t, "\e_Ga=t,t=t,f=24,s=2,v=1,i=8;#{Base64.strict_encode(path)}\e\\").should eq "\e_Gi=8;OK\e\\"
      File.exists?(path).should be_false
      t.kitty_image(8).not_nil!.pixels[0, 4].should eq Bytes[7, 7, 7, 255]
      reply(t, "\e_Ga=t,t=f,f=24,s=2,v=1,i=9;#{Base64.strict_encode(path)}\e\\").should start_with "\e_Gi=9;EBADF"
    end

    it "deletes placements and images" do
      t = term(20, 10)
      t.feed("\e_Ga=T,f=24,s=1,v=1,i=1,q=2;#{rgb(1, 1)}\e\\\e_Ga=T,f=24,s=1,v=1,i=2,q=2;#{rgb(1, 1)}\e\\")
      t.placements.size.should eq 2
      t.feed("\e_Ga=d,d=i,i=1\e\\")
      t.placements.size.should eq 1
      t.kitty_image(1).should_not be_nil
      t.feed("\e_Ga=d,d=A\e\\")
      t.placements.empty?.should be_true
      t.kitty_image(2).should be_nil
    end

    it "deletes by position, column, row and z" do
      t = term(20, 10)
      t.cell_pixels = {10, 20}
      t.feed("\e_Ga=T,f=24,s=20,v=20,i=1,q=2;#{rgb(20, 20)}\e\\")
      t.feed("\e[3;5H\e_Ga=T,f=24,s=10,v=20,i=2,z=3,q=2;#{rgb(10, 20)}\e\\")
      t.placements.size.should eq 2
      t.feed("\e_Ga=d,d=p,x=2,y=1\e\\")
      t.placements.map(&.image.width).should eq [10]
      t.feed("\e_Ga=d,d=z,z=1\e\\")
      t.placements.size.should eq 1
      t.feed("\e_Ga=d,d=x,x=5\e\\")
      t.placements.empty?.should be_true
    end

    it "places relative to another placement" do
      t = term(20, 10)
      t.cell_pixels = {10, 20}
      t.feed("\e_Ga=T,f=24,s=10,v=20,i=1,p=1,q=2;#{rgb(10, 20)}\e\\")
      reply(t, "\e_Ga=T,f=24,s=10,v=20,i=2,P=1,Q=1,H=2,V=1;#{rgb(10, 20)}\e\\").should eq "\e_Gi=2;OK\e\\"
      t.placements.last.parent.should be t.placements.first
      reply(t, "\e_Ga=p,i=2,P=7\e\\").should start_with "\e_Gi=2;ENOPARENT"
    end

    it "drops images when the screen clears" do
      t = term
      t.feed("\e_Ga=T,f=24,s=1,v=1,i=1,q=2;#{rgb(1, 1)}\e\\\e[2J")
      t.placements.empty?.should be_true
    end

    it "forgets its images on a reset" do
      t = term
      t.feed("\e_Ga=t,f=24,s=1,v=1,i=1,q=2;#{rgb(1, 1)}\e\\\ec")
      t.kitty_image(1).should be_nil
    end

    it "draws indexed images in the terminal's colors, again when they change" do
      t = term(20, 10)
      t.colors[1] = "#ff0000"
      t.colors.background = "#000010"
      data = Base64.strict_encode(Bytes[1, 255, 248, 128])
      reply(t, "\e_Ga=T,f=16,s=2,v=1,i=7;#{data}\e\\").should eq "\e_Gi=7;OK\e\\"
      image = t.placements.first.image
      image.pixels.should eq Bytes[255, 0, 0, 255, 0, 0, 16, 128]
      t.colors[1] = "#00ff00"
      image.pixels[0, 4].should eq Bytes[0, 255, 0, 255]
      reply(t, "\e_Ga=T,f=8,s=2,v=1,i=8;#{Base64.strict_encode(Bytes[249, 1])}\e\\")
      t.placements.last.image.pixels[7].should eq 255
      frame = Base64.strict_encode(Bytes.new(8, 1_u8))
      reply(t, "\e_Ga=f,i=7,s=2,v=1,f=32;#{frame}\e\\").should eq "\e_Gi=7;EINVAL:indexed images have no animation\e\\"
      reply(t, "\e_Ga=q,i=9,f=8,s=2,v=1;#{Base64.strict_encode(Bytes[1, 1])}\e\\").should eq "\e_Gi=9;OK\e\\"
      reply(t, "\e_Ga=q,i=9,f=16,s=2,v=1;#{Base64.strict_encode(Bytes[1, 1])}\e\\").should eq "\e_Gi=9;ENODATA:too little data\e\\"
    end

    it "sends the data of images only to programs given the read token" do
      t = term(20, 10)
      reply(t, "\e_Ga=t,f=24,s=1,v=1,i=5,I=3;#{Base64.strict_encode(Bytes[1, 2, 3])}\e\\")
      reply(t, "\e_Ga=r,i=5;#{Base64.strict_encode(Bytes[1])}\e\\").should eq "\e_Gi=5;EPERM:no read token\e\\"
      t.give_read_token
      token = String.new(t.take_output).match!(/\e_Ga=r;([^\e]+)\e\\/)[1]
      reply(t, "\e_Ga=r,i=5;#{token}\e\\").should eq "\e_Gi=5,r=1,f=32,s=1,v=1,m=0;#{Base64.strict_encode(Bytes[1, 2, 3, 255])}\e\\"
      reply(t, "\e_Ga=r,I=3,q=1;#{token}\e\\").should start_with "\e_Gi=5,I=3,r=1,"
      reply(t, "\e_Ga=r,i=5,r=2;#{token}\e\\").should eq "\e_Gi=5;ENOENT:no frame 2\e\\"
      reply(t, "\e_Ga=r,i=6,q=2;#{token}\e\\").should eq ""
      reply(t, "\e_Ga=T,f=8,s=2,v=1,i=8;#{Base64.strict_encode(Bytes[249, 1])}\e\\")
      reply(t, "\e_Ga=r,i=8;#{token}\e\\").should eq "\e_Gi=8,r=1,f=8,s=2,v=1,m=0;#{Base64.strict_encode(Bytes[249, 1])}\e\\"
      big = Bytes.new(4000 * 4, 7_u8)
      reply(t, "\e_Ga=t,f=32,s=4000,v=1,i=10;#{Base64.strict_encode(big)}\e\\")
      chunks = reply(t, "\e_Ga=r,i=10;#{token}\e\\").split("\e\\").reject(&.empty?)
      chunks.size.should eq 6
      chunks[1].should start_with "\e_Gi=10,m=1;"
      chunks[5].should start_with "\e_Gi=10,m=0;"
      Base64.decode(chunks.join(&.split(';', 2)[1])).should eq big
    end
  end

  describe "kitty graphics unicode placeholders" do
    it "shows virtual placements in placeholder cells" do
      t = term(10, 4)
      t.cell_pixels = {10, 20}
      reply(t, "\e_Ga=T,U=1,f=24,s=20,v=40,i=7,c=2,r=2,q=2;#{rgb(20, 40)}\e\\").should eq ""
      t.placements.empty?.should be_true
      t.cursor.should eq({0, 0})
      t.feed("\e[38;5;7m\u{10EEEE}\u0305\u0305\u{10EEEE}\r\n\u{10EEEE}\u030D\u{10EEEE}\e[m x")
      t.row_text(0).should_not eq "  "
      t.cursor.should eq({4, 1})
      t.graphics.inline.size.should eq 1
      t.graphics.inline.values.first.cols.should eq 2
      t.feed("\e_Ga=d,d=I,i=7\e\\")
      t.graphics.inline.empty?.should be_true
      t.kitty_image(7).should be_nil
    end

    it "writes blanks for unknown images" do
      t = term(10, 4)
      t.feed("\e[38;5;9m\u{10EEEE}\u0305\u0305x")
      t.row_text(0).should eq " x"
      t.graphics.inline.empty?.should be_true
    end
  end

  describe "sixel" do
    it "decodes and places an image" do
      t = term(20, 10)
      t.cell_pixels = {10, 20}
      t.feed("ab\eP0;1;0q\"1;1;20;18#1;2;100;0;0#1!20~-!20~-!20~\e\\")
      p = t.placements.last
      {p.image.width, p.image.height}.should eq({20, 18})
      {p.cols, p.rows}.should eq({2, 1})
      p.image.pixels[0, 4].should eq Bytes[255, 0, 0, 255]
      t.cursor.should eq({2, 1})
    end

    it "reports its limits" do
      t = term(10, 5)
      t.cell_pixels = {10, 20}
      reply(t, "\e[?1;1S").should eq "\e[?1;0;1024S"
      reply(t, "\e[?2;1S").should eq "\e[?2;0;100;100S"
      reply(t, "\e[16t").should eq "\e[6;20;10t"
    end
  end
end
