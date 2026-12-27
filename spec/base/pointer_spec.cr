require "spec"
require "../../src/vtutil/base"

describe VTUtil::PointerShape do
  it "round-trips CSS names" do
    VTUtil::PointerShape.values.each do |shape|
      VTUtil::PointerShape.parse_css?(shape.css).should eq shape
    end
    VTUtil::PointerShape::ColResize.css.should eq "col-resize"
    VTUtil::PointerShape.parse_css?("nope").should be_nil
  end

  it "falls back to supported shapes" do
    supported = Set{VTUtil::PointerShape::Pointer, VTUtil::PointerShape::Default}
    VTUtil::PointerShape::Grabbing.resolve(supported).should eq VTUtil::PointerShape::Pointer
    VTUtil::PointerShape::ColResize.resolve(supported).should eq VTUtil::PointerShape::Default
    VTUtil::PointerShape::Text.resolve(Set(VTUtil::PointerShape).new).should be_nil
  end
end
