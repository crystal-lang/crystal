struct LLVM::AttributeWrapper
  def initialize(@unwrap : LibLLVM::AttributeRef)
  end

  def to_unsafe
    @unwrap
  end

  def enum? : Bool
    LibLLVM.is_enum_attribute(self) != 0
  end

  def string? : Bool
    LibLLVM.is_string_attribute(self) != 0
  end

  def type? : Bool
    {% if LibLLVM.has_method?(:is_type_attribute) %}
      LibLLVM.is_type_attribute(self) != 0
    {% else %}
      false
    {% end %}
  end

  def enum_kind : AttributeKind
    raise "String attributes do not have an enum kind" if string?
    AttributeKind.new LibLLVM.get_enum_attribute_kind(self)
  end

  def string_kind : String
    raise "Not a string attribute" unless string?
    ptr = LibLLVM.get_string_attribute_kind(self, out len)
    String.new(ptr, len)
  end

  def enum_value : UInt64
    raise "Not an enum attribute" unless enum?
    LibLLVM.get_enum_attribute_value(self)
  end

  def string_value : String
    raise "Not a string attribute" unless string?
    ptr = LibLLVM.get_string_attribute_value(self, out len)
    String.new(ptr, len)
  end

  def type_value : Type
    {% if LibLLVM.has_method?(:get_type_attribute_value) %}
      raise "Not a type attribute" unless type?
      Type.new LibLLVM.get_type_attribute_value(self)
    {% else %}
      raise "Not a type attribute"
    {% end %}
  end
end
