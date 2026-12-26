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
    block = call.block.should_not be_nil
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
    block = call.block.should_not be_nil
    literal = block.fun_literal.should_not be_nil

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
    block = call.block.should_not be_nil
    literal = block.fun_literal.should_not be_nil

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
    block = call.block.should_not be_nil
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
    block = call.block.should_not be_nil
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
    block = call.block.should_not be_nil
    block.enclosing_call.should be_nil
    literal = block.fun_literal.should_not be_nil
    literal.type.as(ProcInstanceType).return_type.should eq(result.program.nil)
  end
end
