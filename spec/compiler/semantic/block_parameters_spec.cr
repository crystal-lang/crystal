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
