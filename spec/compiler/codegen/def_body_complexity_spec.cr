require "../../spec_helper"

describe Crystal::DefBodyComplexity do
  it "scores primitive operations and dispatch for each method instantiation" do
    result = semantic(<<-CRYSTAL, inject_primitives: true)
      class Foo
        def step
          1
        end
      end

      class Bar
        def step
          2
        end
      end

      class Baz
        def step
          3
        end
      end

      def score(x, flag)
        y = 0
        while flag
          y = y &+ 1
        end
        if flag
          x.step
        else
          y
        end
      end

      score(Bar.new, false)
      score(Foo.new || Bar.new, false)
      score(Foo.new || Bar.new || Baz.new, false)
      CRYSTAL

    calls = result.node.as(Expressions).expressions
    direct = calls[-3].as(Call).target_def
    two_targets = calls[-2].as(Call).target_def
    three_targets = calls[-1].as(Call).target_def

    Crystal::DefBodyComplexity.calculate(direct).should eq(19)
    Crystal::DefBodyComplexity.calculate(two_targets).should eq(22)
    Crystal::DefBodyComplexity.calculate(three_targets).should eq(25)

    Crystal::DefBodyComplexity.calculate(direct, cutoff: 0).should eq(1)
    Crystal::DefBodyComplexity.calculate(direct, cutoff: 1).should eq(11)
    Crystal::DefBodyComplexity.calculate(direct, cutoff: 19).should eq(19)
  end
end
