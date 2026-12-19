require "../../spec_helper"

describe "Block inference" do
  it "narrows a block argument read inside nested blocks" do
    result = semantic(<<-CRYSTAL, inject_primitives: true)
      def invoke
        yield
      end

      def with_value(&block : Int32 | Int64 -> _)
        value = 0
        yield value
        value = 1_i64
      end

      matches = false
      with_value do |value|
        invoke { invoke { matches = value == 0 } }
      end
      CRYSTAL

    with_value = result.node.as(Expressions).last.as(Call)
    outer_invoke = with_value.block.not_nil!.body.as(Call)
    inner_invoke = outer_invoke.block.not_nil!.body.as(Call)
    comparison = inner_invoke.block.not_nil!.body.as(Assign).value.as(Call)
    comparison.obj.not_nil!.type.should eq(result.program.int32)
  end

  it "includes assignments from earlier yields in a block read" do
    assert_type(<<-CRYSTAL) { union_of(int32, int64) }
      def invoke
        yield
      end

      def twice
        yield
        yield
      end

      value = 0
      twice do
        read = invoke { value }
        value = 1_i64
        read
      end
      CRYSTAL
  end

  it "infer type of empty block body" do
    assert_type(<<-CRYSTAL) { nil_type }
      def foo; yield; end

      foo do
      end
      CRYSTAL
  end

  it "infer type of block body" do
    input = parse(<<-CRYSTAL).as(Expressions)
      def foo; yield; end

      foo do
        x = 1
      end
      CRYSTAL
    result = semantic input
    input.last.as(Call).block.should_not(be_nil).body.type.should eq(result.program.int32)
  end

  it "infer type of local variable" do
    assert_type(<<-CRYSTAL) { union_of(char, int32) }
      def foo
        yield 1
      end

      y = 'a'
      foo do |x|
        y = x
      end
      y
      CRYSTAL
  end

  it "infer type of yield" do
    assert_type(<<-CRYSTAL) { int32 }
      def foo
        yield
      end

      foo do
        1
      end
      CRYSTAL
  end

  it "infer type with union" do
    assert_type(<<-CRYSTAL) { union_of(generic_class("Box", int32), generic_class("Box", float64)) }
      class Box(T)
        def tap
          yield self
          self
        end
      end

      a = Box(Int32).new || Box(Float64).new
      a.tap { |x| x }
      CRYSTAL
  end

  it "break from block without value" do
    assert_type(<<-CRYSTAL) { nil_type }
      def foo; yield; end

      foo do
        break
      end
      CRYSTAL
  end

  it "break without value has nil type" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      def foo; yield; 1; end
      foo do
        break if false
      end
      CRYSTAL
  end

  it "types empty block" do
    assert_type(<<-CRYSTAL) { nil_type }
      def foo
        ret = yield
        ret
      end

      foo { }
      CRYSTAL
  end

  it "preserves type filters in block" do
    assert_type(<<-CRYSTAL) { char }
      class Foo
        def bar
          'a'
        end
      end

      def foo
        yield 1
      end

      a = Foo.new || nil
      if a
        foo do |x|
          a.bar
        end
      else
        'b'
      end
      CRYSTAL
  end

  it "checks block type with virtual type" do
    assert_type(<<-CRYSTAL) { int32 }
      require "prelude"

      class Foo
      end

      class Bar < Foo
      end

      a = [] of Foo
      a << Bar.new

      a.map { |x| x.to_s }

      1
      CRYSTAL
  end

  it "maps block of union types to union types" do
    assert_type(<<-CRYSTAL) { array_of(union_of(types["Foo1"].virtual_type, types["Foo2"].virtual_type)) }
      require "prelude"

      class Foo1
      end

      class Bar1 < Foo1
      end

      class Foo2
      end

      class Bar2 < Foo2
      end

      a = [Foo1.new, Foo2.new, Bar1.new, Bar2.new]
      a.map { |x| x }
      CRYSTAL
  end

  it "does next from block without value" do
    assert_type(<<-CRYSTAL) { nil_type }
      def foo; yield; end

      foo do
        next
      end
      CRYSTAL
  end

  it "does next from block with value" do
    assert_type(<<-CRYSTAL) { int32 }
      def foo; yield; end

      foo do
        next 1
      end
      CRYSTAL
  end

  it "does next from block with value 2" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { union_of(int32, bool) }
      def foo; yield; end

      foo do
        if 1 == 1
          next 1
        end
        false
      end
      CRYSTAL
  end

  it "allows yielding multiple types when a union is expected" do
    assert_type(<<-CRYSTAL) { array_of(float64) }
      require "prelude"

      class Foo
        include Enumerable(Int32 | Float64)

        def each
          yield 1
          yield 1.5
        end
      end

      foo = Foo.new
      foo.map &.to_f
      CRYSTAL
  end

  it "allows initialize with yield (#224)" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { int32 }
      class Foo
        @x : Int32

        def initialize
          @x = yield 1
        end

        def x
          @x
        end
      end

      foo = Foo.new do |a|
        a + 1
      end
      foo.x
      CRYSTAL
  end

  it "passes #233: block with initialize with default args" do
    assert_type(<<-CRYSTAL) { types["Foo"] }
      class Foo
        def initialize(x = nil)
          yield
        end
      end

      Foo.new {}
      CRYSTAL
  end

  it "errors if declares def inside block" do
    assert_error <<-CRYSTAL, "can't declare def dynamically"
      def foo
        yield
      end

      foo do
        def bar
        end
      end
      CRYSTAL
  end

  it "errors if declares macro inside block" do
    assert_error <<-CRYSTAL, "can't declare macro dynamically"
      def foo
        yield
      end

      foo do
        macro bar
        end
      end
      CRYSTAL
  end

  it "errors if declares fun inside block" do
    assert_error <<-CRYSTAL, "can't declare fun dynamically"
      def foo
        yield
      end

      foo do
        fun bar : Int32
        end
      end
      CRYSTAL
  end

  it "errors if declares class inside block" do
    assert_error <<-CRYSTAL, "can't declare class dynamically"
      def foo
        yield
      end

      foo do
        class Foo
        end
      end
      CRYSTAL
  end

  it "errors if declares module inside block" do
    assert_error <<-CRYSTAL, "can't declare module dynamically"
      def foo
        yield
      end

      foo do
        module Foo
        end
      end
      CRYSTAL
  end

  it "errors if declares lib inside block" do
    assert_error <<-CRYSTAL, "can't declare lib dynamically"
      def foo
        yield
      end

      foo do
        lib LibFoo
        end
      end
      CRYSTAL
  end

  it "errors if declares alias inside block" do
    assert_error <<-CRYSTAL, "can't declare alias dynamically"
      def foo
        yield
      end

      foo do
        alias A = Int32
      end
      CRYSTAL
  end

  it "errors if declares include inside block" do
    assert_error <<-CRYSTAL, "can't include dynamically"
      def foo
        yield
      end

      foo do
        include Int32
      end
      CRYSTAL
  end

  it "errors if declares extend inside block" do
    assert_error <<-CRYSTAL, "can't extend dynamically"
      def foo
        yield
      end

      foo do
        extend Int32
      end
      CRYSTAL
  end

  it "errors if declares enum inside block" do
    assert_error <<-CRYSTAL, "can't declare enum dynamically"
      def foo
        yield
      end

      foo do
        enum Foo
          A
        end
      end
      CRYSTAL
  end

  it "passes #262" do
    assert_type(<<-CRYSTAL) { array_of(bool) }
      require "prelude"

      h = {} of String => Int32
      h.map { true }
      CRYSTAL
  end

  it "types bug with yield not_nil! that is never not nil" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { nilable(int32) }
      lib LibC
        fun exit : NoReturn
      end

      def foo
        key = nil
        if 1 == 2
          yield LibC.exit
        end
        yield 1
      end

      extra = nil

      foo do |key|
        if 1 == 1
          extra = 1
          extra + key
        end
      end

      extra
      CRYSTAL
  end

  it "types recursive hash assignment" do
    assert_type(<<-CRYSTAL) { array_of int32 }
      require "prelude"

      class Hash
        def map
          ary = Array(typeof(yield first_key, first_value)).new(@size)
          each do |k, v|
            ary.push yield k, v
          end
          ary
        end
      end

      hash = {} of Int32 => Int32
      z = hash.map {|key| key + 1 }
      hash[1] = z.size
      z
      CRYSTAL
  end

  it "errors if invoking new with block when no initialize is defined" do
    assert_error <<-CRYSTAL, "'Foo.new' is not expected to be invoked with a block, but a block was given"
      class Foo
      end

      Foo.new { }
      CRYSTAL
  end

  it "finds type inside module in block" do
    assert_type(<<-CRYSTAL) { types["Moo"].types["Bar"] }
      module Moo
        class Foo
        end

        class Bar
          def initialize(&block : Int32 -> U) forall U
            block
          end
        end
      end

      z = nil
      module Moo
        z = Bar.new { Foo.new }
      end
      z
      CRYSTAL
  end

  it "errors if declares class inside captured block" do
    assert_error <<-CRYSTAL, "can't declare class dynamically"
      def foo(&block)
        block.call
      end

      foo do
        class B
        end
      end
      CRYSTAL
  end

  it "errors if yields from top level" do
    assert_error <<-CRYSTAL, "can't use `yield` outside a method"
      yield
      CRYSTAL
  end

  it "errors on recursive yield" do
    assert_error <<-CRYSTAL, "recursive block expansion"
      def foo
        yield

        foo do
        end
      end

      foo {}
      CRYSTAL
  end

  it "errors on recursive yield with non ProcNotation restriction (#6896)" do
    assert_error <<-CRYSTAL, "recursive block expansion"
      def foo(&block : -> Int32)
        yield

        foo do
          1
        end
      end

      foo { 1 }
      CRYSTAL
  end

  it "errors on recursive yield with ProcNotation restriction" do
    assert_error <<-CRYSTAL, "recursive block expansion"
      def foo(&block : -> Int32)
        yield

        foo do
          1
        end
      end

      foo { 1 }
      CRYSTAL
  end

  it "returns from proc literal" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { union_of int32, float64 }
      foo = ->{
        if 1 == 1
          return 1
        end

        1.5
      }

      foo.call
      CRYSTAL
  end

  it "errors if doing next in proc literal" do
    assert_error <<-CRYSTAL, "invalid next"
      foo = ->{
        next
      }
      foo.call
      CRYSTAL
  end

  it "doesn't crash on #2531" do
    run(<<-CRYSTAL).to_i.should eq(10)
      def foo
        yield
      end

      value = true ? 1 : nil
      foo do
        value ? nil : nil
      end
      value ? 10 : 20
      CRYSTAL
  end

  it "doesn't crash on cleaning up typeof node without dependencies (#8669)" do
    assert_no_errors <<-CRYSTAL
      def foo(&)
      end

      foo do
        typeof(bar)
      end
      CRYSTAL
  end
end
