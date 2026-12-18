require "spec"
require "../support/finalize"
require "../support/interpreted"

private class Inner
  include FinalizeCounter

  def initialize(@key : String)
  end
end

private class Outer
  @inner = Inner.new("reference-storage")
end

describe "Primitives: pointer" do
  describe ".malloc" do
    pending_interpreted "is non-atomic for ReferenceStorage(T) if T is non-atomic (#14692)" do
      FinalizeState.reset
      Outer.unsafe_construct(Pointer(ReferenceStorage(Outer)).malloc(1))
      GC.collect
      FinalizeState.count("reference-storage").should eq(0)
    end
  end

  describe "#realloc" do
    {% unless flag?(:gc_none) || flag?(:wasm32) %}
      pending_interpreted "clears memory added to an atomic allocation" do
        ptr = Pointer(UInt8).malloc(64)
        ptr.fill(64, 1_u8)

        dirty = Pointer(UInt8).malloc(128)
        dirty.fill(128, 0xff_u8)
        LibGC.free(dirty)

        ptr = ptr.realloc(128)

        64.times do |i|
          ptr[i].should eq 1_u8
        end
        (64...128).each do |i|
          ptr[i].should eq 0_u8
        end
      end
    {% end %}
  end
end
