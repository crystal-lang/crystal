# Entry point for linked specs that use the lightweight runtime.
require "compiler_spec_prelude"

{% if flag?(:msvc) %}
  @[Link({{ flag?(:static) ? "libcmt" : "msvcrt" }})]
{% end %}
lib LibCrystalMain
  @[Raises]
  fun __crystal_main(argc : Int32, argv : UInt8**)
end

fun main(argc : Int32, argv : UInt8**) : Int32
  LibCrystalMain.__crystal_main(argc, argv)
  0
rescue ex
  LibC.printf "%s: %s", ex.class.name, ex.message || ""
  1
end
