require "spec"
require "../support/interpreted"

private module TestModule
end

private module TestModuleUnion
end

private module TestModuleVirtual
end

private class BaseClass
  include TestModuleVirtual

  def self.my_instance_type_id
    crystal_instance_type_id
  end
end

private class FooClass < BaseClass
  include TestModule
  include TestModuleUnion
end

private struct FooStruct
  include TestModuleUnion
end

describe Class do
  pending_interpreted describe: "#crystal_instance_type_name" do
    it "returns the name of class type" do
      String.crystal_instance_type_name.should eq "String"
      Int32.crystal_instance_type_name.should eq "Int32"
      Int.crystal_instance_type_name.should eq "Int"
      Reference.crystal_instance_type_name.should eq "Reference"
      Struct.crystal_instance_type_name.should eq "Struct"
      Value.crystal_instance_type_name.should eq "Value"
    end

    it "returns the name of Class" do
      Class.crystal_instance_type_name.should eq "Class"
      Int32.class.crystal_instance_type_name.should eq "Class"
    end

    it "returns the name of generic class type" do
      Hash.crystal_instance_type_name.should eq "Hash(K, V)"
      Hash(Int32, String).crystal_instance_type_name.should eq "Hash(Int32, String)"
    end

    it "returns the name of module type" do
      Enumerable.crystal_instance_type_name.should eq "Enumerable(T)"
      Enumerable(Int32).crystal_instance_type_name.should eq "Enumerable(Int32)"
    end

    it "returns the name of union type" do
      (Int32 | String).crystal_instance_type_name.should eq "(Int32 | String)"
      Union(Int32, String).crystal_instance_type_name.should eq "(Int32 | String)"
    end

    it "returns the name of virtual type" do
      ArgumentError.as(Exception.class).crystal_instance_type_name.should eq "ArgumentError"
      IndexError.as(Exception.class).crystal_instance_type_name.should eq "IndexError"
      Exception.as(Exception.class).crystal_instance_type_name.should eq "Exception"

      (ArgumentError | IndexError).crystal_instance_type_name.should eq "Exception"
    end

    it "returns the name of enum type" do
      Errno.crystal_instance_type_name.should eq "Errno"
      Regex::MatchOptions.crystal_instance_type_name.should eq "Regex::MatchOptions"
    end
  end

  describe "#crystal_instance_type_id" do
    it "returns the instance type ID of class type" do
      String.crystal_instance_type_id.should eq("".crystal_type_id)
      Int32.crystal_instance_type_id.should eq(1.crystal_type_id)
      BaseClass.crystal_instance_type_id.should eq(BaseClass.new.crystal_type_id)
    end

    it "returns a unique instance type ID for union type" do
      type_id = (String | Int32).crystal_instance_type_id
      type_id.should_not eq(String.crystal_instance_type_id)
      type_id.should_not eq(Int32.crystal_instance_type_id)
    end

    it "returns a unique instance type ID for `Union`" do
      type_id = Union(String, Int32).crystal_instance_type_id
      type_id.should_not eq(String.crystal_instance_type_id)
      type_id.should_not eq(Int32.crystal_instance_type_id)
    end

    it "returns a unique instance type ID for module type" do
      TestModule.crystal_instance_type_id.should_not eq(FooClass.crystal_instance_type_id)
      TestModuleUnion.crystal_instance_type_id.should_not eq((FooClass | FooStruct).crystal_instance_type_id)
      TestModuleVirtual.crystal_instance_type_id.should_not eq(BaseClass.crystal_instance_type_id)
    end

    it "returns the instance type ID of virtual type" do
      ArgumentError.as(Exception.class).crystal_instance_type_id.should eq(ArgumentError.crystal_instance_type_id)
      IndexError.as(Exception.class).crystal_instance_type_id.should eq(IndexError.crystal_instance_type_id)
      Exception.as(Exception.class).crystal_instance_type_id.should eq(Exception.crystal_instance_type_id)

      (ArgumentError | IndexError).crystal_instance_type_id.should eq(Exception.crystal_instance_type_id)
    end

    it "works when there are no receivers" do
      BaseClass.my_instance_type_id.should eq(BaseClass.crystal_instance_type_id)
      FooClass.my_instance_type_id.should eq(FooClass.crystal_instance_type_id)
    end
  end
end
