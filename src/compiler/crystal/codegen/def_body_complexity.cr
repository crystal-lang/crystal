require "../semantic"
require "../syntax/visitor"

module Crystal
  # Estimates the cost of an instantiated method's typed body. Calls contribute
  # their dispatch cost and child expressions without traversing their callees.
  #
  # Expects a normalized AST.
  class DefBodyComplexity < Visitor
    getter score = 0

    def self.calculate(definition : Def) : Int32
      visitor = new
      definition.body.accept(visitor)
      visitor.score
    end

    def visit(node : ASTNode)
      true
    end

    def visit(node : Def)
      # Nested definitions, including proc bodies, are compiled separately.
      false
    end

    def visit(node : InstanceVar | ReadInstanceVar | Assign | Primitive)
      @score += 1
      true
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

      @score += cost
      true
    end

    def visit(node : If)
      @score += 3
      true
    end

    def visit(node : While)
      @score += 10
      true
    end

    def visit(node : ExceptionHandler)
      @score += 15
      true
    end
  end
end
