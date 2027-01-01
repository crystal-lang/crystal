require "../abi"

# Based on https://github.com/rust-lang/rust/blob/29ac04402d53d358a1f6200bea45a301ff05b2d1/src/librustc_trans/trans/cabi_x86.rs
class Crystal::ABI::X86 < Crystal::ABI
  def abi_info(args_types : Array(Type), return_type : Type, llvm_typer : LLVMTyper) : FunctionType
    atys = args_types.map { |aty| llvm_typer.llvm_c_type(aty) }
    rty = llvm_typer.llvm_c_return_type(return_type)
    ret_def = !rty.void?
    context = llvm_typer.llvm_context

    ret_ty = compute_return_type(rty, ret_def, context)
    arg_tys = compute_arg_types(atys, context)
    FunctionType.new arg_tys, ret_ty
  end

  def size(type : LLVM::Type)
    target_data.abi_size(type).to_i32
  end

  def align(type : LLVM::Type)
    target_data.abi_alignment(type).to_i32
  end

  private def compute_return_type(rty, ret_def, context)
    if !ret_def
      ArgType.direct(context.void)
    elsif rty.kind == LLVM::Type::Kind::Struct
      # Returning a structure. Most often, this will use
      # a hidden first argument. On some platforms, though,
      # small structs are returned as integers.
      #
      # Some links:
      # http://www.angelcode.com/dev/callconv/callconv.html
      # Clang's ABI handling is in lib/CodeGen/TargetInfo.cpp

      if osx? || windows?
        case target_data.abi_size(rty)
        when 1 then ret_value(rty, context.int8)
        when 2 then ret_value(rty, context.int16)
        when 4 then ret_value(rty, context.int32)
        when 8 then ret_value(rty, context.int64)
        else        ret_pointer(rty, context)
        end
      else
        ret_pointer(rty, context)
      end
    else
      non_struct(rty, context)
    end
  end

  private def compute_arg_types(atys, context)
    atys.map do |t|
      case t.kind
      when LLVM::Type::Kind::Struct
        size = target_data.abi_size(t)
        if size == 0
          ArgType.ignore(t)
        else
          ArgType.indirect(t, context.type_attribute(:by_val, t))
        end
      else
        non_struct(t, context)
      end
    end
  end

  private def ret_value(type, cast)
    ArgType.direct(type, cast)
  end

  private def ret_pointer(type, context)
    ArgType.indirect(type, context.type_attribute(:struct_ret, type))
  end

  private def non_struct(type, context)
    attr = type == context.int1 ? context.enum_attribute(:z_ext) : nil
    ArgType.direct(type, attr: attr)
  end
end
