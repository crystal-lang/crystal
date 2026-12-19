lib LibC
  fun printf(format : UInt8*, ...) : Int32
end

format = "%s"
value = {{ flag?(:release) }} ? "true" : "false"
LibC.printf(pointerof(format.@c), pointerof(value.@c))
