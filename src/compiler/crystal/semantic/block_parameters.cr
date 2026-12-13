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
    def bind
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

    def proc_args(program)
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
