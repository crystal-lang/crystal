module LLVM::ValueMethods
  def initialize(@unwrap : LibLLVM::ValueRef)
  end

  def name=(name)
    LibLLVM.set_value_name2(self, name, name.bytesize)
  end

  def name
    ptr = LibLLVM.get_value_name2(self, out len)
    String.new(ptr, len)
  end

  def kind
    LibLLVM.get_value_kind(self)
  end

  @[Deprecated("Use `#add_call_site_attribute_at` instead")]
  def add_instruction_attribute(index : Int, attribute : LLVM::Attribute, context : LLVM::Context, type : LLVM::Type? = nil)
    return if attribute.value == 0

    attribute.each_kind do |kind|
      LibLLVM.add_call_site_attribute(self, index, attribute_ref(context, kind, type))
    end
  end

  @[Experimental("LLVM attributes do not have a wrapper type yet (#15772)")]
  def add_call_site_attribute_at(index, attribute) : Nil
    LibLLVM.add_call_site_attribute(self, index, attribute)
  end

  def set_instruction_param_alignment(index : Int, alignment : Int)
    LibLLVM.set_instr_param_alignment(self, index, alignment)
  end

  private def attribute_ref(context, kind, type)
    if type.is_a?(Type) && Attribute.requires_type?(kind)
      {% if LibLLVM::IS_LT_120 %}
        raise "Type arguments are only supported on LLVM 12.0 or above"
      {% else %}
        LibLLVM.create_type_attribute(context, kind, type)
      {% end %}
    else
      LibLLVM.create_enum_attribute(context, kind, 0)
    end
  end

  def constant?
    LibLLVM.is_constant(self) != 0
  end

  def type
    Type.new LibLLVM.type_of(self)
  end

  def global_value_type : Type
    Type.new LibLLVM.global_get_value_type(self)
  end

  def thread_local=(thread_local)
    LibLLVM.set_thread_local(self, thread_local ? 1 : 0)
  end

  def thread_local?
    LibLLVM.is_thread_local(self) != 0
  end

  def linkage=(linkage)
    LibLLVM.set_linkage(self, linkage)
  end

  def linkage
    LibLLVM.get_linkage(self)
  end

  def dll_storage_class=(storage_class)
    LibLLVM.set_dll_storage_class(self, storage_class)
  end

  def call_convention=(call_convention)
    LibLLVM.set_instruction_call_convention(self, call_convention)
  end

  def call_convention
    LibLLVM.get_instruction_call_convention(self)
  end

  def global_constant=(global_constant)
    LibLLVM.set_global_constant(self, global_constant ? 1 : 0)
  end

  def global_constant?
    LibLLVM.is_global_constant(self) != 0
  end

  def initializer=(initializer)
    LibLLVM.set_initializer(self, initializer)
  end

  def initializer
    init = LibLLVM.get_initializer(self)
    init ? LLVM::Value.new(init) : nil
  end

  def global_set_metadata(kind : String, metadata : Metadata)
    kind = LibLLVM.get_md_kind_id_in_context(LibLLVM.get_type_context(type), kind, kind.bytesize)
    global_set_metadata(kind, metadata)
  end

  def global_set_metadata(kind, metadata : Metadata)
    LibLLVM.global_set_metadata(self, kind, metadata)
  end

  @[Deprecated("Use a `LLVM::Metadata` for `metadata` instead")]
  def global_set_metadata(kind, metadata)
    global_set_metadata(kind, Metadata.new(metadata))
  end

  def volatile=(volatile)
    LibLLVM.set_volatile(self, volatile ? 1 : 0)
  end

  def ordering=(ordering)
    LibLLVM.set_ordering(self, ordering)
  end

  def alignment=(bytes)
    LibLLVM.set_alignment(self, bytes)
  end

  def const_int_get_sext_value
    LibLLVM.const_int_get_sext_value(self)
  end

  def const_int_get_zext_value
    LibLLVM.const_int_get_zext_value(self)
  end

  def to_value
    LLVM::Value.new @unwrap
  end

  def to_metadata : Metadata
    Metadata.new(LibLLVM.value_as_metadata(self))
  end

  def dump
    LibLLVM.dump_value self
  end

  def inspect(io : IO) : Nil
    LLVM.to_io(LibLLVM.print_value_to_string(self), io)
  end

  def to_unsafe
    @unwrap
  end
end
