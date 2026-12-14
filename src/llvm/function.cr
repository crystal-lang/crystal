require "./value_methods"

struct LLVM::Function
  include LLVM::ValueMethods

  def self.from_value(value : LLVM::ValueMethods)
    new(value.to_unsafe)
  end

  def basic_blocks
    BasicBlockCollection.new self
  end

  def call_convention
    LLVM::CallConvention.new LibLLVM.get_function_call_convention(self)
  end

  def call_convention=(cc)
    LibLLVM.set_function_call_convention(self, cc)
  end

  @[Deprecated("Use `#add_attribute_at` instead")]
  def add_attribute(attribute : Attribute, index = AttributeIndex::FunctionIndex, type : Type? = nil)
    return if attribute.value == 0

    context = LibLLVM.get_module_context(LibLLVM.get_global_parent(self))
    attribute.each_kind do |kind|
      LibLLVM.add_attribute_at_index(self, index, attribute_ref(context, kind, type))
    end
  end

  @[Deprecated("Use `#add_attribute_at` instead")]
  def add_attribute(attribute : String, index = AttributeIndex::FunctionIndex, *, value : String)
    context = LibLLVM.get_module_context(LibLLVM.get_global_parent(self))
    attribute_ref = LibLLVM.create_string_attribute(context, attribute, attribute.bytesize,
      value, value.bytesize)
    LibLLVM.add_attribute_at_index(self, index, attribute_ref)
  end

  @[Deprecated("Use `#add_attribute_at` instead")]
  def add_attribute(attribute : Attribute, index = AttributeIndex::FunctionIndex, *, value)
    return if attribute.value == 0

    context = LibLLVM.get_module_context(LibLLVM.get_global_parent(self))
    attribute.each_kind do |kind|
      attribute_ref = LibLLVM.create_enum_attribute(context, kind, value.to_u64)
      LibLLVM.add_attribute_at_index(self, index, attribute_ref)
    end
  end

  @[Deprecated("Use `#add_attribute_at` instead")]
  def add_target_dependent_attribute(name, value)
    LibLLVM.add_target_dependent_function_attr self, name, value
  end

  @[Experimental("LLVM attributes do not have a wrapper type yet (#15772)")]
  def add_attribute_at(index, attribute) : Nil
    LibLLVM.add_attribute_at_index(self, index, attribute)
  end

  @[Deprecated("Use `#attributes_at` or `#has_attribute_at?` instead")]
  def attributes(index = AttributeIndex::FunctionIndex)
    attrs = Attribute::None
    0.upto(LibLLVM.get_last_enum_attribute_kind) do |kind|
      if LibLLVM.get_enum_attribute_at_index(self, index, kind)
        attrs |= Attribute.from_kind(kind)
      end
    end
    attrs
  end

  @[Experimental("LLVM attributes do not have a wrapper type yet (#15772)")]
  def attributes_at(index)
    count = LibLLVM.get_attribute_count_at_index(self, index)
    Array(LibLLVM::AttributeRef).build(count) do |buffer|
      LibLLVM.get_attributes_at_index(self, index, buffer)
      count
    end
  end

  def has_attribute_at?(index, kind : AttributeKind) : Bool
    !LibLLVM.get_enum_attribute_at_index(self, index, kind).null?
  end

  def has_attribute_at?(index, kind : String) : Bool
    !LibLLVM.get_string_attribute_at_index(self, index, kind, kind.bytesize).null?
  end

  @[Deprecated("Use `#global_value_type` instead")]
  def function_type
    global_value_type
  end

  def return_type
    Type.new LibLLVM.get_return_type(global_value_type)
  end

  def varargs?
    LibLLVM.is_function_var_arg(global_value_type) != 0
  end

  def params
    ParameterCollection.new self
  end

  def personality_function=(fn)
    LibLLVM.set_personality_fn(self, fn)
  end

  def delete
    LibLLVM.delete_function(self)
  end

  def naked?
    has_attribute_at?(AttributeIndex::FunctionIndex, :naked)
  end
end
