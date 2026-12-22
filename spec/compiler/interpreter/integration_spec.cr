{% skip_file if flag?(:without_interpreter) %}
require "./spec_helper"

describe Crystal::Repl::Interpreter do
  context "integration" do
    it "does IO.pipe (checks that StaticArray is passed correctly to C calls)" do
      interpret(<<-CRYSTAL, prelude: "prelude").should eq(%("hello"))
        IO.pipe do |r, w|
          w.puts "hello"
          r.gets.not_nil!
        end
      CRYSTAL
    end

    it "does caller" do
      interpret(<<-CRYSTAL, prelude: "prelude").should eq(%(":6:5 in 'bar'"))
        def foo
          bar
        end

        def bar
          caller[0]
        end

        foo
      CRYSTAL
    end
  end
end
