require "../semantic"
require "../syntax/visitor"

module Crystal
  # Estimates the cost of an instantiated method's typed body. Calls contribute
  # their dispatch cost and child expressions without traversing their callees.
  #
  # Expects a normalized AST.
  class DefBodyComplexity < Visitor
    getter score = 0

    def initialize(@cutoff : Int32 = Int32::MAX)
    end

    # Returns the score so far if it exceeds the maximum during traversal.
    def self.calculate(definition : Def, cutoff : Int32 = Int32::MAX) : Int32
      visitor = new(cutoff)
      definition.body.accept(visitor)
      visitor.score
    end

    def visit_any(node)
      @score <= @cutoff
    end

    def visit(node : ASTNode)
      true
    end

    def visit(node : Def)
      # Nested definitions, including proc bodies, are compiled separately.
      false
    end

    def visit(node : InstanceVar | ReadInstanceVar | Assign | Primitive)
      add_score(1)
    end

    def visit(node : Call)
      if expanded = node.expanded
        expanded.accept(self)
        return false
      end

      cost = 3

      if targets = node.target_defs
        if targets.size == 1
          case targets.first.body
          when Var
            cost = 0
          when Primitive
            cost = 1
          end
        else
          cost = 3 * targets.size.clamp(1..)
        end
      end

      add_score(cost)
    end

    def visit(node : If)
      add_score(3)
    end

    def visit(node : While)
      add_score(10)
    end

    def visit(node : ExceptionHandler)
      add_score(15)
    end

    private def add_score(cost)
      @score += cost
      @score <= @cutoff
    end
  end
end
