require "../../spec_helper"

describe "Block capture" do
  it "reuses a tuple-unpacking implementation without inserting assignments twice" do
    result = semantic(<<-CRYSTAL, inject_primitives: true)
      def capture(&block : {Int32, Char} -> _)
        block
      end

      capture do |x, y|
        x
        y
      end
      CRYSTAL

    call = result.node.as(Expressions).last.as(Call)
    block = call.block.not_nil!
    literal = block.fun_literal.as(ProcLiteral)
    body = literal.def.body.as(Expressions)
    expressions = body.expressions.dup
    expressions.size.should eq(4)
    expressions[0].should be_a(Assign)
    expressions[1].should be_a(Assign)

    2.times { call.recalculate }

    block.fun_literal.should be(literal)
    literal.def.body.should be(body)
    body.expressions.size.should eq(expressions.size)
    body.expressions.zip(expressions) { |actual, original| actual.should be(original) }
  end

  it "reuses an existing implementation without revisiting or rebuilding it" do
    block = Block.new([] of Var, Nop.new)
    existing = ProcLiteral.new(Def.new("->", [] of Arg, Nop.new))
    block.fun_literal = existing
    parameters = BlockParameters.new(block, nil)

    # No visitor is installed: reuse must not visit a new implementation.
    captured = block.capture(Call.new("foo"), parameters, [] of Arg, nil, nil)

    captured.should be(existing)
    block.fun_literal.should be(existing)
  end

  it "uses the explicit proc argument as the captured implementation" do
    result = semantic(<<-CRYSTAL)
      def capture(&block : Int32 -> Int32)
        block
      end

      capture(&->(value : Int32) { value })
      CRYSTAL

    call = result.node.as(Expressions).last.as(Call)
    call.block.not_nil!.fun_literal.should be(call.block_arg.not_nil!)
  end
end

describe "Block inference" do
  it "passes &->f" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { int32 }
      def foo
      end

      def bar(&block)
        yield
        1
      end

      bar &->foo
      CRYSTAL
  end

  it "errors if returns from captured block" do
    assert_error <<-CRYSTAL, "can't return from captured block, use next"
      def foo(&block)
        block
      end

      def bar
        foo do
          return
        end
      end

      bar
      CRYSTAL
  end

  it "errors if breaks from captured block" do
    assert_error <<-CRYSTAL, "can't break from captured block, try using `next`."
      def foo(&block)
        block
      end

      def bar
        foo do
          break
        end
      end

      bar
      CRYSTAL
  end

  it "does next from captured block" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { union_of int32, float64 }
      def foo(&block : -> T) forall T
        block
      end

      f = foo do
        if 1 == 1
          next 1
        end

        next 1.5
      end

      f.call
      CRYSTAL
  end
end
