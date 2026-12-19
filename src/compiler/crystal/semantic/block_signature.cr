module Crystal
  # A method's block expectations prepared for a supplied block's parameter shape.
  #
  # Input restrictions are resolved in the caller's match context. The return
  # restriction may remain unresolved until the supplied block is checked.
  struct BlockSignature
    # Fresh, mutable binding nodes for this match. Proc-notation inputs are
    # packed according to the supplied block's splat parameter, if any.
    getter yield_vars : Array(Var)?

    # The return restriction: unresolved syntax for proc notation, a resolved
    # type for an alias/typedef, or nil when no return restriction is specified.
    getter output : ASTNode | Type | Nil

    # Initially resolved only for the alias/typedef path, with Void normalized
    # to Nil. A nil value does not mean there is no return restriction: proc
    # notation can still specify one in `output`.
    getter output_type : Type?

    # Type lookup is supplied by the call to preserve its exception context.
    # Resolution is match-specific; do not reuse across free-variable contexts.
    def initialize(program, restriction, block, &lookup_type : ASTNode -> Type)
      if restriction.is_a?(ProcNotation)
        if inputs = restriction.inputs
          yield_types = resolve_inputs(inputs) { |input| yield input }
          pack_block_splat(program, block, yield_types)
          @yield_vars = yield_types.map_with_index { |type, i| Var.new("var#{i}", type) }
        end
        @output = restriction.output
      elsif restriction
        proc_type = resolve_proc_type(restriction) { |node| yield node }
        @yield_vars = proc_type.arg_types.map_with_index do |input, i|
          Var.new("var#{i}", input.virtual_type)
        end
        @output = output = proc_type.return_type
        @output_type = output.void? ? program.nil : output
      end
    end

    private def resolve_inputs(inputs, &lookup_type : ASTNode -> Type)
      yield_types = Array(Type).new(inputs.size + 1)
      inputs.each do |input|
        if input.is_a?(Splat)
          tuple_type = yield input.exp
          unless tuple_type.is_a?(TupleInstanceType)
            input.raise "expected type to be a tuple type, not #{tuple_type}"
          end
          tuple_type.tuple_types.each do |arg_type|
            MainVisitor.check_type_allowed_as_proc_argument(input, arg_type)
            yield_types << arg_type.virtual_type
          end
        else
          arg_type = yield input
          MainVisitor.check_type_allowed_as_proc_argument(input, arg_type)
          yield_types << arg_type.virtual_type
        end
      end
      yield_types
    end

    private def pack_block_splat(program, block, yield_types)
      return unless splat_index = block.splat_index

      if yield_types.size < block.args.size - 1
        block.raise "too many block parameters (given #{block.args.size - 1}+, expected maximum #{yield_types.size})"
      end
      splat_range = (splat_index..splat_index - block.args.size)
      yield_types[splat_range] = program.tuple_of(yield_types[splat_range])
    end

    private def resolve_proc_type(restriction, &lookup_type : ASTNode -> Type)
      # An alias or typedef may specify a proc type instead of proc notation.
      type = (yield restriction).remove_typedef
      return type if type.is_a?(ProcInstanceType)

      if type.is_a?(ProcType)
        restriction.raise "can't create an instance of generic class #{type} without specifying its type vars"
      else
        restriction.raise "expected block type to be a function type, not #{type}"
      end
    end
  end
end
