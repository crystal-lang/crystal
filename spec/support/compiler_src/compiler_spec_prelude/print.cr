require "./lib_c"

def print(value : Int)
  LibC.printf("%lld", value.to_i64!)
end

def print(value : UInt8 | UInt16 | UInt32 | UInt64 | UInt128)
  LibC.printf("%llu", value.to_u64!)
end

def print(value : Float)
  LibC.printf("%.17g", value.to_f64!)
end

def print(value : Bool)
  print(value ? "true" : "false")
end

def print(value : String)
  LibC.printf("%s", value)
end

def print(value)
  print("ERROR: unsupported type in print(value)")
end
