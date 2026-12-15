module LLVM::AttributeMethods
  def initialize(@unwrap : LibLLVM::AttributeRef)
  end

  def to_unsafe
    @unwrap
  end
end

struct LLVM::EnumAttribute
  include AttributeMethods

  def kind : AttributeKind
    AttributeKind.new LibLLVM.get_enum_attribute_kind(self)
  end

  def value : UInt64
    LibLLVM.get_enum_attribute_value(self)
  end
end

struct LLVM::StringAttribute
  include AttributeMethods

  def kind : String
    ptr = LibLLVM.get_string_attribute_kind(self, out len)
    String.new(ptr, len)
  end

  def value : String
    ptr = LibLLVM.get_string_attribute_value(self, out len)
    String.new(ptr, len)
  end
end

struct LLVM::TypeAttribute
  include AttributeMethods

  def kind : AttributeKind
    AttributeKind.new LibLLVM.get_enum_attribute_kind(self)
  end

  def value : Type
    {% if LibLLVM.has_method?(:get_type_attribute_value) %}
      Type.new LibLLVM.get_type_attribute_value(self)
    {% else %}
      raise NotImplementedError.new("LLVM::TypeAttribute#value")
    {% end %}
  end
end
