require "./codegen"

class Crystal::CodeGenVisitor
  class Context
    property fun : LLVM::Function
    property fun_type : LLVM::Type
    property fun_debug_params = [] of LLVM::Metadata
    property proc_literal_counts : Hash(UInt64, Int32)?
    property type : Type
    property vars : Hash(String, LLVMVar)
    property return_type : Type?
    property return_phi : Phi?
    property break_phi : Phi?
    property next_phi : Phi?
    property while_block : LLVM::BasicBlock?
    property! block : Block
    property! block_context : Context
    # When set (multi-dispatch on block return type), yield to the associated
    # block reads this cached value instead of inlining block.body. The block
    # was already evaluated at the call site; each dispatched typed_def reuses
    # that single result. Tuple is {block, value, value_type}.
    property cached_block_result : {Block, LLVM::Value, Type}?
    property closure_vars : Array(MetaVar)?
    property closure_type : LLVM::Type?
    property closure_ptr : LLVM::Value?
    property closure_skip_parent : Bool
    property closure_parent_context : Context?
    property closure_self : Type?

    def initialize(@fun, @fun_type, @type, @vars = LLVMVars.new)
      @closure_skip_parent = false
    end

    def block_context=(@block_context : Nil)
    end

    def reset_closure
      @closure_vars = nil
      @closure_type = nil
      @closure_ptr = nil
      @closure_skip_parent = false
      @closure_parent_context = nil
      @closure_self = nil
    end

    def clone
      context = Context.new @fun, @fun_type, @type, @vars
      context.proc_literal_counts = @proc_literal_counts
      context.return_type = @return_type
      context.return_phi = @return_phi
      context.break_phi = @break_phi
      context.next_phi = @next_phi
      context.while_block = @while_block
      if block = @block
        context.block = block
      end
      context.block_context = @block_context
      context.cached_block_result = @cached_block_result
      context.closure_vars = @closure_vars
      context.closure_type = @closure_type
      context.closure_ptr = @closure_ptr
      context.closure_skip_parent = @closure_skip_parent
      context.closure_parent_context = @closure_parent_context
      context.closure_self = @closure_self
      context
    end

    def add_fun_debug_param(debug_type)
      fun_debug_params << debug_type if debug_type
    end
  end

  def with_cloned_context(new_context = @context, &)
    with_context(new_context.clone) { |ctx| yield ctx }
  end

  def with_context(new_context, &)
    old_context = @context
    @context = new_context
    value = yield old_context
    @context = old_context
    value
  end
end
