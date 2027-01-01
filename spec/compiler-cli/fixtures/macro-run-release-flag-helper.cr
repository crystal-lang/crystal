lib LibC
  fun puts(str : UInt8*) : Int32
end

value = {{ flag?(:release) }} ? "true" : "false"
LibC.puts(pointerof(value.@c))
