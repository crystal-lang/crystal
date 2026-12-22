require "../../spec_helper"

describe "Semantic: fun" do
  it "errors if defining class inside fun through macro (#6874)" do
    assert_error <<-CRYSTAL, "can't define class inside fun"
      macro m
        class Foo
        end
      end

      fun foo
        m
      end
      CRYSTAL
  end

  it "doesn't error if defining the same variadic top-level fun twice" do
    assert_type(<<-CRYSTAL) { int64 }
      fun foo(x : Int32, ...) : Int64
        0_i64
      end

      fun foo(x : Int32, ...) : Int64
        0_i64
      end

      foo(1)
      CRYSTAL
  end
end
