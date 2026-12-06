require "spec"

private module TestModule
end

private module TestModuleUnion
end

private module TestModuleVirtual
end

private class BaseClass
  include TestModuleVirtual

  def my_type_id
    crystal_type_id
  end

  def self.my_type_id
    crystal_type_id
  end
end

private class FooClass < BaseClass
  include TestModule
  include TestModuleUnion
end

private class BarClass < BaseClass
end

private abstract struct BaseStruct
end

private struct FooStruct < BaseStruct
  include TestModuleUnion
end

private struct BarStruct < BaseStruct
end

describe Object do
  describe "#crystal_type_id" do
    it "returns the type ID of class type" do
      "".crystal_type_id.should eq(String.crystal_instance_type_id)
      1.crystal_type_id.should eq(Int32.crystal_instance_type_id)
      BaseClass.new.crystal_type_id.should eq(BaseClass.crystal_instance_type_id)
    end

    it "returns the type ID of union type" do
      1.as(Int32 | String).crystal_type_id.should eq(1.crystal_type_id)
      "".as(Int32 | String).crystal_type_id.should eq("".crystal_type_id)
    end

    it "returns the type ID of virtual class" do
      FooClass.new.as(BaseClass).crystal_type_id.should eq(FooClass.new.crystal_type_id)
      BarClass.new.as(BaseClass).crystal_type_id.should eq(BarClass.new.crystal_type_id)
      BaseClass.new.as(BaseClass).crystal_type_id.should eq(BaseClass.new.crystal_type_id)
    end

    it "returns the type ID of virtual struct" do
      FooStruct.new.as(BaseStruct).crystal_type_id.should eq(FooStruct.new.crystal_type_id)
      BarStruct.new.as(BaseStruct).crystal_type_id.should eq(BarStruct.new.crystal_type_id)
    end

    it "returns the type ID of module type" do
      FooClass.new.as(TestModule).crystal_type_id.should eq(FooClass.new.crystal_type_id)

      FooClass.new.as(TestModuleUnion).crystal_type_id.should eq(FooClass.new.crystal_type_id)
      FooStruct.new.as(TestModuleUnion).crystal_type_id.should eq(FooStruct.new.crystal_type_id)

      FooClass.new.as(TestModuleVirtual).crystal_type_id.should eq(FooClass.new.crystal_type_id)
      BarClass.new.as(TestModuleVirtual).crystal_type_id.should eq(BarClass.new.crystal_type_id)
      BaseClass.new.as(TestModuleVirtual).crystal_type_id.should eq(BaseClass.new.crystal_type_id)
    end

    it "returns the type ID of metaclass type" do
      String.crystal_type_id.should eq("".class.unsafe_as(Int32))
      Int32.crystal_type_id.should eq(1.class.unsafe_as(Int32))
    end

    it "returns the type ID of virtual metaclass type" do
      FooClass.as(BaseClass.class).crystal_type_id.should eq(FooClass.crystal_type_id)
      BarClass.as(BaseClass.class).crystal_type_id.should eq(BarClass.crystal_type_id)
      BaseClass.as(BaseClass.class).crystal_type_id.should eq(BaseClass.crystal_type_id)
    end

    it "works when there are no receivers" do
      FooClass.new.my_type_id.should eq(FooClass.new.crystal_type_id)
      BarClass.new.my_type_id.should eq(BarClass.new.crystal_type_id)
      BaseClass.new.my_type_id.should eq(BaseClass.new.crystal_type_id)

      FooClass.my_type_id.should eq(FooClass.crystal_type_id)
      BarClass.my_type_id.should eq(BarClass.crystal_type_id)
      BaseClass.my_type_id.should eq(BaseClass.crystal_type_id)
    end
  end
end
