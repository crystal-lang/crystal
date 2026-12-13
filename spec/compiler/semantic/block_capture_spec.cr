require "../../spec_helper"

describe "Block capture" do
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
