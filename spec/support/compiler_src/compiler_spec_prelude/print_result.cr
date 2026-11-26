require "./lib_c"

def print_compiler_spec_result(value : Int)
  LibC.printf("%lld", value.to_i64!)
end

def print_compiler_spec_result(value : UInt8 | UInt16 | UInt32 | UInt64 | UInt128)
  LibC.printf("%llu", value.to_u64!)
end

def print_compiler_spec_result(value : Float)
  LibC.printf("%.17g", value.to_f64!)
end

def print_compiler_spec_result(value : Bool)
  print_compiler_spec_result(value ? "true" : "false")
end

def print_compiler_spec_result(value : String)
  LibC.printf("%s", value)
end

def print_compiler_spec_result(value)
  print_compiler_spec_result("ERROR: unsupported type in print_compiler_spec_result(value)")
end
