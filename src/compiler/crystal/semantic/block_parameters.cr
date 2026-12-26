module Crystal
  # Binds a supplied block's parameters to the yield variables for one match.
  # Also prepares the corresponding proc arguments when the block is captured.
  struct BlockParameters
    # The single tuple input to unpack into individual block parameters, if any.
    getter unpack_type : TupleInstanceType?

    def initialize(@block : Block, @yield_vars : Array(Var)?)
      if yield_vars = @yield_vars
        tuple_type = yield_vars.first?.try &.type.as?(TupleInstanceType)
        if yield_vars.size == 1 && tuple_type && @block.args.size > 1 && !@block.splat_index
          @unpack_type = tuple_type
        end
      end
    end

    # Establish parameter types and dependencies before visiting the block body.
    def bind : Nil
      yield_vars = @yield_vars
      return unless yield_vars

      if tuple_type = @unpack_type
        tuple_type.tuple_types.each_with_index do |type, i|
          arg = @block.args[i]?
          arg.type = type if arg
        end
      else
        yield_vars.each_with_index do |yield_var, i|
          arg = @block.args[i]?
          arg.bind_to(yield_var) if arg
        end
      end
    end

    # Check an explicit proc argument against the prepared yield parameters.
    # Report errors at the call site, as for an ordinary block argument mismatch.
    def check_proc_arg(call_block_arg, call) : Nil
      arg_types = call_block_arg.type.as(ProcInstanceType).arg_types
      yield_vars = @yield_vars
      expected_size = yield_vars.try(&.size) || 0
      if arg_types.size != expected_size
        call.wrong_number_of "block argument's parameters", arg_types.size, expected_size
      end
      return unless yield_vars

      yield_vars.each_with_index do |yield_var, i|
        arg_type = arg_types[i]
        if yield_var.type != arg_type
          call.raise "expected block argument's parameter ##{i + 1} to be #{yield_var.type}, not #{arg_type}"
        end
      end
    end

    # A block like `|x, y|` can unpack a single tuple. The proc still takes
    # one argument, so we unpack it inside the proc body.
    def proc_args(program) : Array(Arg)
      if yield_vars = @yield_vars
        if @unpack_type
          [Arg.new(program.new_temp_var_name, type: yield_vars.first.type)]
        else
          yield_vars.map_with_index do |var, i|
            arg_name = @block.args[i]?.try(&.name) || program.new_temp_var_name
            Arg.new(arg_name, type: var.type)
          end
        end
      else
        [] of Arg
      end
    end
  end
end
