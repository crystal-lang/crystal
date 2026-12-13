require "../../spec_helper"

describe Crystal::BlockParameters do
  it "propagates later yield variable widening into the parameter and block result" do
    program = Program.new
    yield_var = Var.new("yielded", program.int32)
    parameter = Var.new("value")
    body = Var.new("value")
    block = Block.new([parameter], body)

    # Establish the body/result dependencies as block visitation would.
    body.bind_to(parameter)
    block.bind_to(body)

    parameters = BlockParameters.new(block, [yield_var])
    parameters.bind

    parameter.type.should eq(program.int32)
    block.type.should eq(program.int32)

    widened_type = program.union_of(program.int32, program.char)
    yield_var.type = widened_type

    parameter.type.should eq(widened_type)
    body.type.should eq(widened_type)
    block.type.should eq(widened_type)
  end
end

describe "Block inference" do
  it "infer type of block parameter" do
    input = parse(<<-CRYSTAL).as(Expressions)
      def foo
        yield 1
      end

      foo do |x|
        1
      end
      CRYSTAL
    result = semantic input
    mod = result.program
    input.last.as(Call).block.should_not(be_nil).args[0].type.should eq(mod.int32)
  end

  it "uses block arg, too many parameters" do
    assert_error <<-CRYSTAL, "too many block parameters (given 1, expected maximum 0)"
      def foo
        yield
      end

      foo do |x|
        x
      end
      CRYSTAL
  end

  it "yields with different types" do
    assert_type(<<-CRYSTAL) { union_of(int32, char) }
      def foo
        yield 1
        yield 'a'
      end

      foo do |x|
        x
      end
      CRYSTAL
  end

  it "reports error if yields a type that's not that one in the block specification" do
    assert_error <<-CRYSTAL, "argument #1 of yield expected to be Int32, not Float64"
      def foo(&block: Int32 -> )
        yield 10.5
      end

      foo {}
      CRYSTAL
  end

  it "reports error if yields a type that's not that one in the block specification" do
    assert_error <<-CRYSTAL, "argument #1 of yield expected to be Int32, not (Float64 | Int32)"
      def foo(&block: Int32 -> )
        yield (1 || 1.5)
      end

      foo {}
      CRYSTAL
  end

  it "reports error if yields a type that later changes and that's not that one in the block specification" do
    assert_error <<-CRYSTAL, "argument #1 of yield expected to be Int32, not (Float64 | Int32)"
      def foo(&block: Int32 -> )
        a = 1
        while true
          yield a
          a = 1.5
        end
      end

      foo {}
      CRYSTAL
  end

  it "reports error if missing arguments to yield" do
    assert_error <<-CRYSTAL, "wrong number of yield arguments (given 1, expected 2)"
      def foo(&block: Int32, Int32 -> )
        yield 1
      end

      foo { |x| x }
      CRYSTAL
  end

  it "errors when using local variable with block parameter name" do
    assert_error "def foo; yield 1; end; foo { |a| }; a",
      "undefined local variable or method 'a'"
  end

  it "ignores block parameter if not used" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { int32 }
      def foo(&block)
        yield 1
      end

      foo do |x|
        x + 1
      end
      CRYSTAL
  end

  it "uses block var with same name as local var" do
    assert_type(<<-CRYSTAL) { int32 }
      def foo
        yield true
      end

      a = 1
      foo do |a|
        a
      end
      a
      CRYSTAL
  end

  it "doesn't assign block variable type to last value (#694)" do
    assert_type(<<-CRYSTAL) { int32 }
      def foo
        yield 1
      end

      z = 1
      foo do |x|
        z = x
        x = "a"
      end
      z
      CRYSTAL
  end

  it "doesn't mix local var with block var, using break (#2314)" do
    assert_type(<<-CRYSTAL) { bool }
      def foo
        yield 1
      end

      x = true
      foo do |x|
        break
      end
      x
      CRYSTAL
  end

  it "doesn't mix local var with block var, using next (#2314)" do
    assert_type(<<-CRYSTAL) { bool }
      def foo
        yield 1
      end

      x = true
      foo do |x|
        next
      end
      x
      CRYSTAL
  end

  it "yields splat" do
    assert_type(<<-CRYSTAL) { tuple_of([char, int32]) }
      def foo
        tup = {1, 'a'}
        yield *tup
      end

      foo do |x, y|
        {y, x}
      end
      CRYSTAL
  end

  it "yields splat and non splat" do
    assert_type(<<-CRYSTAL) { tuple_of([nilable(char), union_of(int32, bool)]) }
      def foo
        tup = {1, 'a'}
        yield *tup

        yield true, nil
      end

      foo do |x, y|
        {y, x}
      end
      CRYSTAL
  end

  it "uses splat in block parameter" do
    assert_type(<<-CRYSTAL) { tuple_of([int32, char]) }
      def foo
        yield 1, 'a'
      end

      foo do |*args|
        args
      end
      CRYSTAL
  end

  it "uses splat in block parameter, many args" do
    assert_type(<<-CRYSTAL) { tuple_of([int32, tuple_of([char, bool, nil_type]), float64, string]) }
      def foo
        yield 1, 'a', true, nil, 1.5, "hello"
      end

      foo do |x, *y, z, w|
        {x, y, z, w}
      end
      CRYSTAL
  end

  it "uses splat in block parameter, but not enough yield expressions" do
    assert_error <<-CRYSTAL, "too many block parameters (given 3+, expected maximum 1)"
      def foo
        yield 1
      end

      foo do |x, y, z, *w|
        {x, y, z, w}
      end
      CRYSTAL
  end

  it "errors if splat parameter becomes a union" do
    assert_error <<-CRYSTAL, "yield argument to block splat parameter must be a Tuple"
      def foo
        yield 1
        yield 1, 2
      end

      foo do |*args|
      end
      CRYSTAL
  end

  it "auto-unpacks tuple" do
    assert_type(<<-CRYSTAL) { tuple_of([int32, char]) }
      def foo
        tup = {1, 'a'}
        yield tup
      end

      foo do |x, y|
        {x, y}
      end
      CRYSTAL
  end

  it "auto-unpacks tuple, less than max" do
    assert_type(<<-CRYSTAL) { tuple_of([int32, char]) }
      def foo
        tup = {1, 'a', true}
        yield tup
      end

      foo do |x, y|
        {x, y}
      end
      CRYSTAL
  end

  it "auto-unpacks with block arg type" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { int32 }
      def foo(&block : {Int32, Int32} -> _)
        yield({1, 2})
      end

      foo do |x, y|
        x + y
      end
      CRYSTAL
  end

  it "auto-unpacks tuple, captured block" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { tuple_of([int32, char]) }
      def foo(&block : {Int32, Char} -> _)
        tup = {1, 'a'}
        block.call tup
      end

      foo do |x, y|
        {x, y}
      end
      CRYSTAL
  end

  it "keeps a tuple intact for a captured block with one parameter" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { tuple_of([int32, char]) }
      def foo(&block : {Int32, Char} -> _)
        block.call({1, 'a'})
      end

      foo { |value| value }
      CRYSTAL
  end

  it "prepares unnamed proc arguments for ignored captured block parameters" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { int32 }
      def foo(&block : Int32, Char -> _)
        block.call(1, 'a')
      end

      foo { |value| value }
      CRYSTAL
  end

  it "auto-unpacks tuple, captured empty block" do
    assert_no_errors <<-CRYSTAL, inject_primitives: true
      def foo(&block : {Int32, Char} -> _)
        tup = {1, 'a'}
        block.call tup
      end

      foo do |x, y|
      end
      CRYSTAL
  end

  it "auto-unpacks tuple, captured block with multiple statements" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { tuple_of([float64, int32, bool]) }
      def foo(&block : {Float64, Int32} -> _)
        tup = {1.0, 3}
        block.call tup
      end

      foo do |x, y|
        z = x < y
        {x, y, z}
      end
      CRYSTAL
  end

  it "auto-unpacks tuple, less than max, captured block" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { tuple_of([int32, char]) }
      def foo(&block : {Int32, Char, Bool} -> _)
        tup = {1, 'a', true}
        block.call tup
      end

      foo do |x, y|
        {x, y}
      end
      CRYSTAL
  end

  it "doesn't auto-unpack tuple, more args" do
    assert_error <<-CRYSTAL, "too many block parameters (given 3, expected maximum 2)"
      def foo
        tup = {1, 'a'}
        yield tup, true
      end

      foo do |x, y, z|
      end
      CRYSTAL
  end

  it "auto-unpacks tuple, too many args" do
    assert_error <<-CRYSTAL, "too many block parameters (given 3, expected maximum 2)"
      def foo
        tup = {1, 'a'}
        yield tup
      end

      foo do |x, y, z|
      end
      CRYSTAL
  end

  it "auto-unpacks tuple, too many args, captured block" do
    assert_error <<-CRYSTAL, "too many block parameters (given 3, expected maximum 2)"
      def foo(&block : {Int32, Char} -> _)
        tup = {1, 'a'}
        block.call tup
      end

      foo do |x, y, z|
      end
      CRYSTAL
  end

  it "unpacks block argument" do
    assert_type(<<-CRYSTAL) { tuple_of([int32, char]) }
      def foo
        yield({1, 'a'})
      end

      foo do |(x, y)|
        {x, y}
      end
      CRYSTAL
  end

  ["break", "next"].each do |transfer|
    it "keeps unpacked parameters local on early #{transfer}" do
      assert_type(<<-CRYSTAL) { tuple_of [union_of(int32, char), bool] }
        def invoke
          yield({1})
        end

        def joined(flag : Bool)
          value = 1
          shadow = false
          invoke do |(shadow)|
            if flag
              value = 'a'
              shadow = 1.5
              #{transfer} :done
            end
            value = 2
          end
          {value, shadow}
        end

        joined(true)
        CRYSTAL
    end
  end

  it "correctly types unpacked tuple block arg after block (#3339)" do
    assert_type(<<-CRYSTAL) { int32 }
      def foo
        yield({""})
      end

      i = 1
      foo do |(i)|

      end
      i
      CRYSTAL
  end

  it "respects block arg restriction when block has a splat parameter (#6473)" do
    assert_type(<<-CRYSTAL) { int32 }
      def foo(&block : Int32 ->)
        yield 1
      end

      def bar(x)
        x
      end

      foo do |*x|
        bar(*x)
      end
      CRYSTAL
  end

  it "respects block arg restriction when block has a splat parameter (2) (#9524)" do
    assert_type(<<-CRYSTAL) { tuple_of([int32, int32]) }
      def foo(&block : {Int32, Int32} ->)
        yield({1, 2})
      end

      def bar(x)
        x
      end

      foo do |*x|
        bar(*x)
      end
      CRYSTAL
  end
end
