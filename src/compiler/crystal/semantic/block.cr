class Crystal::Block
  # Capture this block once, even when several overloads match. For `foo &bar`,
  # check `bar` against the block signature and reuse it directly. Otherwise,
  # turn the block into a ProcLiteral and infer its type.
  # Return checking is left to the call's match context.
  def capture(call, parameters, fun_args, output, output_type, *, may_inline = false) : ASTNode
    if fun_literal = self.fun_literal
      return fun_literal
    end

    if call_block_arg = call.block_arg
      parameters.check_proc_arg(call_block_arg, call)
      fun_literal = call_block_arg
    else
      # Inline and captured visits must not overwrite each other's nested
      # block variables, regardless of which overload is visited first (#18204).
      capture_body = visited? || may_inline ? body.clone : body
      a_def = captured_def(call, fun_args, parameters.unpack_type, capture_body)
      fun_literal = ProcLiteral.new(a_def).at(call)
      fun_literal.expected_return_type = output_type if output_type
      fun_literal.from_block = true
      fun_literal.force_nil = true unless output
      fun_literal.accept call.parent_visitor
    end

    self.fun_literal = fun_literal
    fun_literal
  end

  private def captured_def(call, fun_args, unpack_type, capture_body)
    if unpack_type
      if args.size > unpack_type.tuple_types.size
        raise "too many block parameters (given #{args.size}, expected maximum #{unpack_type.tuple_types.size})"
      end
      capture_body = unpack_body(fun_args.first.name, capture_body)
    else
      if args.size > fun_args.size
        call.wrong_number_of "block parameters", args.size, fun_args.size
      end
    end

    a_def = Def.new("->", fun_args, capture_body).at(self)
    a_def.captured_block = true
    a_def
  end

  private def unpack_body(tuple_name, old_body)
    return old_body if old_body.is_a?(Nop)

    unpack_exps = Array(ASTNode).new(args.size + 1)
    args.each_with_index do |arg, i|
      call = Call.new(Var.new(tuple_name), "[]", NumberLiteral.new(i))
      unpack_exps << Assign.new(Var.new(arg.name), call)
    end

    if old_body.is_a?(Expressions)
      old_body.expressions[0...0] = unpack_exps
      old_body
    else
      unpack_exps << old_body
      Expressions.new(unpack_exps)
    end
  end
end
