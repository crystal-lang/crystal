require "../../spec_helper"

# Start with a typed capture, then rematch it with different bindings for the
# same restriction without depending on overload resolution order.
private def capture_for_rematching(*, free_vars = nil)
  result = semantic(<<-CRYSTAL)
    def capture(&block : -> _)
      block
    end

    capture { 1 }
    CRYSTAL

  call = result.node.as(Expressions).last.as(Call)
  restriction = ProcNotation.new(nil, Crystal::Path.new("Expected"))
  a_def = Def.new("capture", block_arg: Arg.new("block", restriction: restriction), free_vars: free_vars)
  a_def.uses_block_arg = true
  {call, a_def}
end

describe "Block return checking" do
  it "recalculates the call when a changed captured return is published through the block" do
    result = semantic(<<-CRYSTAL)
      def capture(&block : -> U) forall U
        block
        U
      end

      capture { 1 }
      CRYSTAL

    call = result.node.as(Expressions).last.as(Call)
    block = call.block.not_nil!
    literal = block.fun_literal.as(ProcLiteral)
    call.type.should eq(result.program.int32.metaclass)

    block.type = result.program.int32
    literal.def.body.type = result.program.char
    literal.return_type.should eq(result.program.char)

    # Exercise the block-to-call dependency, not propagation from the literal.
    block.type = result.program.char

    call.type.should eq(result.program.char.metaclass)
    block.fun_literal.should be(literal)
  end

  it "checks a reused implementation against each match's bound return expectation" do
    call, a_def = capture_for_rematching(free_vars: ["Expected"])
    program = call.program
    block = call.block.not_nil!
    literal = block.fun_literal.not_nil!

    # The same syntax and implementation must not reuse a previous context's
    # acceptance decision, nor let a rejected context poison a later match.
    [program.int32, program.char, program.int32].each do |expected|
      context = MatchContext.new(program, program, def_free_vars: ["Expected"])
      context.bind_free_var("Expected", expected)
      match = Match.new(a_def, [] of Type, context)
      if expected == program.int32
        call.match_block_arg(match).last.should eq(literal.type)
      else
        expect_raises(TypeException, "expected block to return Expected, not Int32") do
          call.match_block_arg(match)
        end
      end
      block.fun_literal.should be(literal)
      context.bound_free_var?("Expected").should eq(expected)
    end
  end

  it "passes differing resolved expectations through reuse and return application" do
    call, a_def = capture_for_rematching
    program = call.program
    block = call.block.not_nil!
    literal = block.fun_literal.not_nil!

    # Expected is supplied by the lookup context, not a method free variable:
    # each match must resolve and apply its own non-nil expected return type.
    [program.union_of(program.int32, program.char), program.int32].each do |expected|
      context = MatchContext.new(program, program)
      context.bind_free_var("Expected", expected)
      match = Match.new(a_def, [] of Type, context)
      call.match_block_arg(match).last.should eq(literal.type)
      block.fun_literal.should be(literal)
      block.type.should eq(expected)
      block.freeze_type.should eq(expected)
    end
  end

  it "applies the captured return restriction and observes the block" do
    result = semantic(<<-CRYSTAL)
      def capture(&block : -> Int32)
        block
      end

      capture { 1 }
      CRYSTAL

    call = result.node.as(Expressions).last.as(Call)
    block = call.block.not_nil!
    block.type.should eq(result.program.int32)
    block.freeze_type.should eq(result.program.int32)
    block.enclosing_call.should be(call)
  end

  it "applies the inline return restriction without captured-return observation" do
    result = semantic(<<-CRYSTAL)
      def invoke(&block : -> Int32)
        yield
      end

      invoke { 1 }
      CRYSTAL

    call = result.node.as(Expressions).last.as(Call)
    block = call.block.not_nil!
    block.type.should eq(result.program.int32)
    block.freeze_type.should eq(result.program.int32)
    block.enclosing_call.should be_nil
  end

  it "does not observe a captured return when no output is specified" do
    result = semantic(<<-CRYSTAL)
      def capture(&block : ->)
        block
      end

      capture { 1 }
      CRYSTAL

    call = result.node.as(Expressions).last.as(Call)
    block = call.block.not_nil!
    block.enclosing_call.should be_nil
    block.fun_literal.not_nil!.type.as(ProcInstanceType).return_type.should eq(result.program.nil)
  end
end

describe "Block inference" do
  it "infers type of block before call" do
    result = assert_type(<<-CRYSTAL) { generic_class "Foo", float64 }
      struct Int32
        def foo
          10.5
        end
      end

      class Foo(T)
        def initialize(x : T)
          @x = x
        end
      end

      def bar(&block : Int32 -> U) forall U
        Foo(U).new(yield 1)
      end

      bar { |x| x.foo }
      CRYSTAL
    mod = result.program
    type = result.node.type.as(GenericClassInstanceType)
    type.type_vars["T"].type.should eq(mod.float64)
    type.instance_vars["@x"].type.should eq(mod.float64)
  end

  it "reports error if block didn't return expected type" do
    assert_error <<-CRYSTAL, "expected block to return Float64, not Char"
      def foo(&block: Int32 -> Float64)
        yield 1
      end

      foo { 'a' }
      CRYSTAL
  end

  it "reports error if block type doesn't match" do
    assert_error <<-CRYSTAL, "expected block to return Float64, not (Float64 | Int32)"
      def foo(&block: Int32 -> Float64)
        yield 1
      end

      foo { 1 || 1.5 }
      CRYSTAL
  end

  it "reports error if block changes type" do
    assert_error <<-CRYSTAL, "type must be Float64"
      def foo(&block: Int32 -> Float64)
        yield 1
      end

      a = 10.5
      while true
        foo { a }
        a = 1
      end
      CRYSTAL
  end

  it "reports error on method instantiate (#4543)" do
    assert_error <<-CRYSTAL, "expected block to return Int32, not UInt32"
      class Foo
        @foo = 42

        def initialize(&block : -> Int32)
          @foo = yield
        end
      end

      Foo.new { 42u32 }
      CRYSTAL
  end

  it "matches block arg return type" do
    assert_type(<<-CRYSTAL) { generic_class "Foo", float64 }
      class Foo(T)
      end

      def foo(&block: Int32 -> Foo(T)) forall T
        yield 1
        Foo(T).new
      end

      foo { Foo(Float64).new }
      CRYSTAL
  end

  it "error with self output type doesn't match" do
    assert_error <<-CRYSTAL, "expected block to return Foo, not Int32"
      class Foo
        def foo(&block : Int32 -> self )
          yield 1
        end
      end

      f = Foo.new
      f.foo { 1 }
      CRYSTAL
  end

  it "allows invoking method on a object of a captured block with a type that was never instantiated" do
    assert_type(<<-CRYSTAL) { proc_of(types["Bar"], void) }
      class Bar
        def initialize(@bar : NoReturn)
        end

        def bar
          @bar
        end
      end

      def foo(&block : Bar ->)
        block
      end

      def method(bar)
        bar.bar
      end

      foo do |bar|
        method(bar).baz
      end
      CRYSTAL
  end

  it "ignores void return type (#427)" do
    assert_type(<<-CRYSTAL) { nil_type }
      lib Fake
        fun foo(func : -> Void)
      end

      def foo(&block : -> Void)
        Fake.foo block
      end

      foo do
        1
      end
      CRYSTAL
  end

  it "ignores void return type (2) (#427)" do
    assert_type(<<-CRYSTAL) { int32 }
      def foo(&block : Int32 -> Void)
        yield 1
      end

      foo do
        1
      end
      CRYSTAL
  end

  it "ignores void return type (3) (#427)" do
    assert_type(<<-CRYSTAL) { int32 }
      alias Alias = Int32 -> Void

      def foo(&block : Alias)
        yield 1
      end

      foo do
        1
      end
      CRYSTAL
  end

  it "ignores void return type (4)" do
    assert_type(<<-CRYSTAL) { int32 }
      alias Alias = Void

      def foo(&block : -> Alias)
        yield
      end

      foo do
        1
      end
      CRYSTAL
  end

  it "uses block return type as return type, even if can't infer block type" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { int32 }
      class Foo
        def initialize(@foo : Int32)
        end

        def foo
          @foo
        end
      end

      def bar(&block : -> Int32)
        block
      end

      f = ->(x : Foo) {
        bar { x.foo }
      }

      foo = Foo.new(100)
      block = f.call(foo)
      block.call
      CRYSTAL
  end

  it "recalculates call that uses block arg output as free var" do
    assert_type(<<-CRYSTAL) { union_of(char, int32).metaclass }
      def foo(&block : Int32 -> U) forall U
        block
        U
      end

      class Foo
        def initialize
          @x = 1
        end

        def x=(@x : Char)
        end

        def bar
          foo do |x|
            @x
          end
        end
      end

      z = Foo.new.bar
      Foo.new.x = 'a'
      z
      CRYSTAL
  end

  it "binds to proc, not only to its body (#1796)" do
    assert_type(<<-CRYSTAL) { union_of(int32, char).metaclass }
      def yielder(&block : Int32 -> U) forall U
        yield 1
        U
      end

      yielder { next 'a' if true; 1 }
      CRYSTAL
  end

  it "binds block return type free variable even if there are no block parameters (#1797)" do
    assert_type(<<-CRYSTAL) { int32.metaclass }
      def yielder(&block : -> U) forall U
        yield
        U
      end

      yielder { 1 }
      CRYSTAL
  end

  it "sets captured block type to that of restriction" do
    assert_type(<<-CRYSTAL) { proc_of(union_of(int32, string)) }
      def foo(&block : -> Int32 | String)
        block
      end

      foo { 1 }
      CRYSTAL
  end

  it "sets captured block type to that of restriction with alias" do
    assert_type(<<-CRYSTAL) { proc_of(union_of(int32, string)) }
      alias Alias = -> Int32 | String
      def foo(&block : Alias)
        block
      end

      foo { 1 }
      CRYSTAL
  end

  it "matches block with generic type and free var" do
    assert_type(<<-CRYSTAL) { int32.metaclass }
      class Foo(T)
      end

      def foo(&block : -> Foo(T)) forall T
        block
        T
      end

      foo { Foo(Int32).new }
      CRYSTAL
  end

  ["Object", "Bar | Object", "(Object ->)", "( -> Object)"].each do |string|
    it "errors if using #{string} as block return type (#2358)" do
      assert_error <<-CRYSTAL, "use a more specific type"
        class Foo(T)
        end

        class Bar
        end

        def capture(&block : -> #{string})
          block
        end

        capture { 1 }
        CRYSTAL
    end
  end

  it "uses free var in return type in captured block" do
    assert_type(<<-CRYSTAL) { int32.metaclass }
      class U
      end

      def foo(&block : -> U) forall U
        block
        U
      end

      foo { 1 }
      CRYSTAL
  end

  it "uses free var in return type with tuple type" do
    assert_type(<<-CRYSTAL) { tuple_of([tuple_of([int32, int32]), tuple_of([int32, int32]).metaclass]) }
      class T; end

      class U; end

      class Foo(T)
        def initialize(@x : T)
        end

        def foo(&block : T -> U) forall U
          {yield(@x), U}
        end
      end

      Foo.new(1).foo { |x| {x, x} }
      CRYSTAL
  end

  it "reports mismatch with generic argument type in output type" do
    assert_error(<<-CRYSTAL, "expected block to return String, not Int32")
      class Foo(T)
        def foo(&block : -> T)
        end
      end

      Foo(String).new.foo { 1 }
      CRYSTAL
  end

  it "can infer block type given that the method has a return type (#7160)" do
    assert_type(<<-CRYSTAL) { int32 }
      struct Int32
        def self.foo
          0
        end
      end

      class Node
        @child : Node?

        def sum : Int32
          if child = @child
            child.call(&.sum)
          else
            0
          end
        end

        def call(&block : self -> T) forall T
          T.foo
        end
      end

      Node.new.sum
      CRYSTAL
  end

  it "allows underscore in block return type even if the return type can't be computed" do
    assert_no_errors <<-CRYSTAL
      def foo(& : -> _)
        yield
      end

      def recursive
        if true
          foo { recursive }
        end
      end

      recursive
      CRYSTAL
  end

  it "doesn't fail with 'already had enclosing call' (#11200)" do
    assert_no_errors <<-CRYSTAL
      def capture(&block)
        block
      end

      abstract class Foo
      end

      class Bar(Input) < Foo
        def method
        end

        def foo
          capture do
            self.method
            Baz(Input)
          end
        end
      end

      class Baz(Input) < Bar(Input)
      end

      foo = Bar(Bool).new.as(Foo)
      foo.foo
      CRYSTAL
  end

  it "renders expected block return type of a free variable on mismatch" do
    assert_error(<<-CRYSTAL, "expected block to return Int64, not String")
      struct Foo
        def bar(arg : U, &block : -> U) forall U
        end
      end

      Foo.new.bar(1_i64) { "hi" }
      CRYSTAL
  end
end
