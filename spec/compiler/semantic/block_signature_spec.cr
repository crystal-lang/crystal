require "../../spec_helper"

describe "Block inference" do
  it "infers type of block before call taking other args free vars into account" do
    assert_type(<<-CRYSTAL) { generic_class "Foo", float64 }
      class Foo(X)
        def initialize(x : X)
          @x = x
        end
      end

      def foo(x : U, &block: U -> T) forall T, U
        Foo(T).new(yield x)
      end

      a = foo(1) do |x|
        10.5
      end
      CRYSTAL
  end

  it "infers type of block with generic type" do
    assert_type(<<-CRYSTAL) { float64 }
      class Foo(T)
      end

      def foo(&block: Foo(Int32) -> )
        yield Foo(Int32).new
      end

      foo do |x|
        10.5
      end
      CRYSTAL
  end

  it "infer type with self block arg" do
    assert_type(<<-CRYSTAL) { nilable types["Foo"] }
      class Foo
        def foo(&block : self -> )
          yield self
        end
      end

      f = Foo.new
      a = nil
      f.foo do |x|
        a = x
      end
      a
      CRYSTAL
  end

  it "error with self input type doesn't match" do
    assert_error <<-CRYSTAL, "argument #1 of yield expected to be Foo, not Int32"
      class Foo
        def foo(&block : self -> )
          yield 1
        end
      end

      f = Foo.new
      f.foo {}
      CRYSTAL
  end

  it "resolves block signatures for multiple receiver types at one call site" do
    result = assert_type(<<-CRYSTAL) { union_of(int32, char) }
      class Receiver(T)
        def initialize(@value : T)
        end

        def apply(&block : T ->)
          yield @value
        end
      end

      receiver = Receiver.new(1) || Receiver.new('a')
      receiver.apply { |value| value }
      CRYSTAL

    call = result.node.as(Expressions).last.as(Call)
    call.target_defs.not_nil!.size.should eq(2)
    call.block.not_nil!.args.first.type.should eq(result.program.union_of(result.program.int32, result.program.char))
  end

  it "resolves splatted block signatures for independent generic calls" do
    assert_type(<<-CRYSTAL) { tuple_of([tuple_of([int32, char]), tuple_of([bool])]) }
      def apply(values : T, &block : *T -> U) forall T, U
        yield *values
      end

      first = apply({1, 'a'}) { |*values| values }
      second = apply({true}) { |*values| values }
      {first, second}
      CRYSTAL
  end

  it "errors if a block signature input splat is not a tuple" do
    assert_error <<-CRYSTAL, "expected type to be a tuple type, not Int32"
      def foo(&block : *Int32 ->)
        yield
      end

      foo { }
      CRYSTAL
  end

  it "allows alias as block fun type" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { int32 }
      alias Alias = Int32 -> Int32

      def foo(&block : Alias)
        block.call(1)
      end

      foo do |x|
        x + 1
      end
      CRYSTAL
  end

  it "errors if alias is not a fun type" do
    assert_error <<-CRYSTAL, "expected block type to be a function type, not Int32"
      alias Alias = Int32

      def foo(&block : Alias)
        block.call(1)
      end

      foo do |x|
        x + 1
      end
      CRYSTAL
  end

  it "errors if proc is not instantiated" do
    assert_error <<-CRYSTAL, "can't create an instance of generic class Proc(*T, R) without specifying its type vars"
      def capture(&block : Proc)
        block
      end

      capture { }
      CRYSTAL
  end

  it "yields in overload, matches type" do
    assert_type(<<-CRYSTAL) { union_of(int32, int64) }
      struct Int
        def foo(&block : self ->)
          yield self
        end
      end

      (1 || 1_i64).foo do |x|
        x
      end
      CRYSTAL
  end

  it "reports mismatch with generic argument type in input type" do
    assert_error(<<-CRYSTAL, "argument #1 of yield expected to be String, not Int32")
      class Foo(T)
        def foo(&block : T -> )
          yield 1
        end
      end

      Foo(String).new.foo {}
      CRYSTAL
  end
end
