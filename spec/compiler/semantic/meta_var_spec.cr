require "../../spec_helper"

describe Crystal::MetaVar do
  it "removes only the selected observer from inline and overflowing lists" do
    program = Program.new
    [1, 2, 4].each do |count|
      count.times do |index|
        input = MetaVar.new("value", program.int32)
        reads = Array.new(count) { Var.new("value").tap(&.bind_to(input)) }
        input.remove_observer(reads[index])
        input.type = program.char
        reads.each_with_index do |read, i|
          read.type.should be(i == index ? program.int32 : program.char)
        end
      end
    end
  end
end
