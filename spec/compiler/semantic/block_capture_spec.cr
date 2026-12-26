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
    block = call.block.should_not be_nil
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
    block = call.block.should_not be_nil
    block_arg = call.block_arg.should_not be_nil
    block.fun_literal.should be(block_arg)
  end
end
