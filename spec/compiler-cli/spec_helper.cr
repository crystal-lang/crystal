require "spec"
require "./support/expectations"
require "../support/tempfile"

CRYSTAL_BIN = ENV.fetch("CRYSTAL_SPEC_COMPILER_BIN") { Path[Dir.current, ".build", "crystal"].to_s }

def crystal(*args : String, env = nil)
  Process.capture_result(CRYSTAL_BIN, *args, env: env)
end

def fixture_path(name : String)
  File.expand_path(File.join(__DIR__, "fixtures", name))
end
