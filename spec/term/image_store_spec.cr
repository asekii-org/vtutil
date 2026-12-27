require "spec"
require "../../src/vtutil/term"

private alias Terminal = VTUtil::Terminal

private def image(width = 2, height = 2) : Terminal::Image
  Terminal::Image.new(width, height, Bytes.new(width * height * 4, 255_u8))
end

private def stored : {Terminal, Terminal::ImageStore}
  term = Terminal.new(10, 5)
  term.cell_pixels = {2, 2}
  {term, term.image_store}
end

describe Terminal::ImageStore do
  it "keeps images by id and finds the newest by number" do
    _, store = stored
    first = image
    store.store(1, first, number: 7)
    store.store(2, image, number: 7)
    store[1]?.should be first
    store.includes?(3).should be_false
    store.id_for_number?(7).should eq 2
    store.store(1, image, number: 7)
    store.id_for_number?(7).should eq 1
    store.id_for_number?(8).should be_nil
  end

  it "moves a placement placed again with its id" do
    term, store = stored
    store.store(1, image)
    first = store.place(1, 5, at: {0, 0})
    second = store.place(1, 5, at: {2, 1})
    first.placed?.should be_false
    store.placement?(1, 5).should be second
    store.name_of?(second).should eq({1_u32, 5_u32})
    store.place(1, at: {4, 1})
    store.place(1, at: {6, 1})
    term.placements.size.should eq 3
    expect_raises(KeyError) { store.place(9) }
  end

  it "removes everything showing an image stored over" do
    term, store = stored
    store.store(1, image)
    store.place(1, 2, at: {0, 0})
    virtual = store.place_virtual(1, 3, 2, 1, {0, 0, 2, 2})
    term.write_image(virtual.inline)
    store.store(1, image)
    term.placements.should be_empty
    store.virtual?(1, 3).should be_nil
    term.graphics.inline.should be_empty
  end

  it "finds virtual placements by id, the first for 0" do
    _, store = stored
    store.store(4, image)
    a = store.place_virtual(4, 1, 1, 1, {0, 0, 2, 2})
    b = store.place_virtual(4, 2, 1, 1, {0, 0, 2, 2})
    store.virtual?(4, 2).should be b
    store.virtual?(4, 0).should be a
    store.virtual?(4, 3).should be_nil
    store.place_virtual(4, 1, 2, 2, {0, 0, 2, 2}).should_not be a
  end

  it "removes, releases and forgets" do
    term, store = stored
    store.store(1, image)
    store.store(2, image)
    store.place(1, 1, at: {0, 0})
    store.place_virtual(2, 1, 1, 1, {0, 0, 2, 2})
    store.remove { |id, _| id == 1 }.should eq [1_u32]
    store.release(1)
    store.includes?(1).should be_false
    store.release(2)
    store.includes?(2).should be_true
    term.remove_images { true }
    store.place(2, 9, at: {0, 0})
    term.remove_images { true }
    store.placement?(2, 9).should be_nil
    term.reset
    store.includes?(2).should be_false
  end

  it "makes the cells of a virtual placement again after the terminal cleared them" do
    term, store = stored
    store.store(1, image)
    virtual = store.place_virtual(1, 1, 1, 1, {0, 0, 2, 2})
    made = virtual.inline
    term.clear_images
    virtual.inline.should_not be made
  end
end
