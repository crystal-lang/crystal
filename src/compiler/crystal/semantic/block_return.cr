module Crystal
  # Checks a block's return restriction in one method match and applies the
  # resulting types and dependencies. Captured and inline blocks have different
  # inference rules and are checked separately.
  struct BlockReturn
    @output : ASTNode | Type | Nil
    @declared_output_type : Type?

    def initialize(@call : Call, @block : Block, @match : Match, signature : BlockSignature)
      @output = signature.output
      @declared_output_type = signature.output_type
    end

    # Reuse the implementation, but check its return against every match.
    def capture(parameters : BlockParameters, *, may_inline : Bool) : Type
      fun_args = parameters.proc_args(program)
      expected_type = resolve_capture_expectation
      literal = @block.capture(@call, parameters, fun_args, @output, expected_type, may_inline: may_inline)
      proc_type = if inferred = literal.type?
                    check_inferred_capture(inferred, fun_args, expected_type)
                  else
                    infer_capture_type(fun_args)
                  end
      observe_capture if @output
      proc_type
    end

    private def resolve_capture_expectation
      output = @output
      # For `&block : -> U` with a free U, the block's return type determines
      # U, not the other way around.
      return @declared_output_type if @match.def.free_var?(output)
      return @declared_output_type unless output.is_a?(ASTNode) && !output.is_a?(Underscore)

      resolve_expected_type(output)
    end

    # A captured block's return type may bind a free variable. Recalculate the
    # call when that type changes, after checking the current result.
    private def observe_capture
      @block.remove_enclosing_call(@call)
      @block.set_enclosing_call(@call)
    end

    def check_and_apply_inline : Nil
      output = @output
      # An underscore leaves the inline block's return type unrestricted.
      return unless output && !output.is_a?(Underscore)

      if block_type = @block.type?
        @block.freeze_type = check_inferred_inline(block_type, output)
      else
        check_uninferred_inline(output)
      end
    end

    private def resolve_expected_type(output)
      type = context.defining_type.lookup_type?(output, self_type: context.instantiated_type.instance_type, free_vars: context.bound_free_vars, allow_typeof: false)
      return unless type

      type = program.nil if type.void?
      unless type.can_be_stored?
        output.raise "can't use #{type} as a block return type yet, use a more specific type"
      end
      type.virtual_type
    end

    private def check_inferred_capture(proc_type, fun_args, expected_type)
      block_type = proc_type.as(ProcInstanceType).return_type
      output = @output
      return proc_type unless output

      context.def_free_vars = @match.def.free_vars
      matched = block_type.restrict(output, context)
      if !matched && !void_return_type?(output)
        if output.is_a?(ASTNode) && !output.is_a?(Underscore) && block_type.no_return?
          block_type = lookup_type(output).virtual_type
          apply_return_type(expected_type || block_type)
          return program.proc_of(fun_args, block_type)
        end
        @call.raise "expected block to return #{output}, not #{block_type}"
      elsif expected_type
        # Keep the declared return type in the dependency merge even if the
        # body later reports a narrower type.
        @block.bind_to(@block)
        apply_return_type(expected_type)
      end
      proc_type
    end

    # The captured proc may not have a type yet. Use the declared return
    # restriction when possible so inference can continue.
    private def infer_capture_type(fun_args)
      output = @output
      unless output
        @block.body.type = program.void
        @block.type = program.void
        return program.proc_of(fun_args, program.void)
      end

      if !@match.def.free_var?(output) && output.is_a?(ASTNode) && !output.is_a?(Underscore)
        type = lookup_type(output).virtual_type
        type = program.nil if type.void?
        apply_return_type(type)
        program.proc_of(fun_args, type)
      else
        cant_infer_return_type
      end
    end

    # An inline block without an inferred type can defer return checking
    # only if its return restriction can already be resolved.
    private def check_uninferred_inline(output)
      unless output.is_a?(ASTNode) && !@match.def.free_var?(output)
        cant_infer_return_type
      end

      begin
        lookup_type(output).virtual_type
      rescue Crystal::CodeError
        cant_infer_return_type
      end
    end

    private def check_inferred_inline(block_type, output)
      context.def_free_vars = @match.def.free_vars
      matched = block_type.restrict(output, context)
      return block_type if matched && block_type.implements?(matched)
      return block_type if void_return_type?(output)
      return resolve_noreturn_inline(output, block_type) if output.is_a?(ASTNode) && block_type.no_return?

      raise_inline_mismatch(output, block_type)
    end

    private def resolve_noreturn_inline(output, block_type)
      lookup_type(output).virtual_type
    rescue ex : Crystal::CodeError
      @call.raise "couldn't match #{block_type} to #{output}", ex
    end

    private def raise_inline_mismatch(output, block_type)
      output_name = case output
                    when Self
                      context.instantiated_type
                    when Crystal::Path
                      context.defining_type.lookup_type_var(output, context.bound_free_vars)
                    else
                      output
                    end
      @call.raise "expected block to return #{output_name}, not #{block_type}"
    end

    private def apply_return_type(type)
      @block.type = type
      @block.freeze_type = type
    end

    private def context
      @match.context
    end

    private def program
      @call.program
    end

    private def lookup_type(node)
      @call.lookup_node_type(context, node)
    end

    private def void_return_type?(output)
      type = output.is_a?(Path) ? lookup_type(output) : output
      type.is_a?(Type) && (type.void? || type.nil_type?)
    end

    private def cant_infer_return_type
      @call.raise "can't infer block return type, try to cast the block body with `as`. See: https://crystal-lang.org/reference/syntax_and_semantics/as.html#usage-for-when-the-compiler-cant-infer-the-type-of-a-block"
    end
  end
end
