# Based on https://github.com/rust-lang/rust/blob/d3e1ccdf40ae7b7a6dc81edc073d80dad7b66f75/compiler/rustc_target/src/callconv/powerpc.rs
require "../abi"

class Crystal::ABI::PPC < Crystal::ABI
  def initialize(target_machine : LLVM::TargetMachine)
    @linux = target_machine.triple =~ /-linux-(?:musl|gnu|uclibc)/
    super(target_machine)
  end

  def align(type : LLVM::Type) : Int32
    align(type, 4)
  end

  def size(type : LLVM::Type) : Int32
    size(type, 4)
  end

  def abi_info(args_types : Array(Type), return_type : Type, llvm_typer : LLVMTyper) : FunctionType
    args_tys = args_types.map { |arg_type| compute_arg_type(arg_type, llvm_typer) }
    ret_ty = compute_return_type(return_type, llvm_typer)
    FunctionType.new(args_tys, ret_ty)
  end

  private def compute_arg_type(arg_type, llvm_typer)
    aty = llvm_typer.llvm_c_type(arg_type)
    llvm_context = llvm_typer.llvm_context

    if size(aty) == 0
      if @linux
        ArgType.indirect(aty, llvm_context.type_attribute(:by_val, aty))
      else
        ArgType.ignore(aty)
      end
    else
      classify(arg_type, aty, llvm_context, is_ret: false)
    end
  end

  private def compute_return_type(return_type, llvm_typer)
    rty = llvm_typer.llvm_c_return_type(return_type)
    llvm_context = llvm_typer.llvm_context

    if rty.void?
      ArgType.direct(llvm_context.void)
    else
      classify(return_type, rty, llvm_context, is_ret: true)
    end
  end

  private def classify(type, ty, llvm_context, is_ret)
    case ty.kind
    when LLVM::Type::Kind::Integer
      case type
      when BoolType
        ArgType.direct(ty, attr: llvm_context.enum_attribute(:z_ext))
      when IntegerType
        extend_int(type, ty, llvm_context)
      when EnumType
        extend_int(type.base_type, ty, llvm_context)
      else
        raise "BUG: unexpected integer type #{type}"
      end
    when LLVM::Type::Kind::Pointer, LLVM::Type::Kind::Double, LLVM::Type::Kind::Float
      ArgType.direct(ty)
    else
      attr = is_ret ? llvm_context.type_attribute(:struct_ret, ty) : llvm_context.type_attribute(:by_val, ty)
      ArgType.indirect(ty, attr)
    end
  end

  # Values shorter than a word are sign or zero-extended as necessary.
  private def extend_int(type : IntegerType, ty, llvm_context)
    attr = type.signed? ? llvm_context.enum_attribute(:s_ext) : llvm_context.enum_attribute(:z_ext) if type.bits < 32
    ArgType.direct(ty, attr: attr)
  end
end
