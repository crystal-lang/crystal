require "spec"
require "./support/expectations"
require "../support/tempfile"

CRYSTAL_BIN = ENV.fetch("CRYSTAL_SPEC_COMPILER_BIN") do
  Path[Dir.current, ".build", "crystal"].to_s
end
COMPILER_CLI_SPEC_CACHE_DIR = File.join(SPEC_TEMPFILE_PATH, "compiler-cli-cache")

def crystal(*args : String, env = {} of String => String)
  default_env = {"CRYSTAL_CACHE_DIR" => COMPILER_CLI_SPEC_CACHE_DIR}
  Process.capture_result(CRYSTAL_BIN, *args, env: default_env.merge(env))
end

def fixture_path(name : String)
  File.expand_path(File.join(__DIR__, "fixtures", name))
end
