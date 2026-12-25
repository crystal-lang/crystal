require "../../spec_helper"

private def assert_after_cleanup(before, after)
  node = Parser.parse(before)
  result = semantic node
  result.node.to_s.strip.should eq(after.strip)
end

describe "cleanup" do
  it "errors if assigning var to itself" do
    assert_error "a = 1; a = a", "expression has no effect"
  end

  it "errors if assigning instance var to itself" do
    assert_error <<-CRYSTAL, "expression has no effect"
      class Foo
        def initialize
          @a = 1; @a = @a
        end
      end
      Foo.new
      CRYSTAL
  end

  it "strip tuple elements after unreachable element" do
    assert_after_cleanup "{1, while true; end, 2}", "1\nwhile true\nend"
  end

  it "strip named-tuple elements after unreachable element" do
    assert_after_cleanup "{foo: 1, bar: while true; end, baz: 2}", "1\nwhile true\nend"
  end

  it "keeps side effects before a no-return argument in a proc literal (#17999)" do
    # The cleanup fallback emits a `raise` call for an untyped body. Stub
    # `raise` here so the spec stays valid without the prelude and a regression
    # fails on the asserted output instead of an undefined method error.
    assert_after_cleanup <<-CRYSTAL, <<-CRYSTAL2
      def raise(message)
      end

      def foo(x : Int32)
        x
      end

      def noreturn
        while true
        end
      end

      x = 0
      bar = -> { foo((x = 1; noreturn)) }
      CRYSTAL
      def raise(message)
      end

      def foo(x : Int32)
        x
      end

      def noreturn
        while true
        end
      end

      x = 0
      bar = -> do
        (x = 1
        noreturn)
      end
      CRYSTAL2
  end

  # it "errors comparison of unsigned integer with zero or negative literal" do
  #   error = "comparison of unsigned integer with zero or negative literal will always be false"
  #   assert_error "1_u32 < 0", error
  #   assert_error "1_u32 <= -1", error
  #   assert_error "0 > 1_u32", error
  #   assert_error "-1 >= 1_u32", error
  # end
end
