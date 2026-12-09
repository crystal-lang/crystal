require "spec"
require "./support/expectations"
require "../support/tempfile"

CRYSTAL_BIN = ENV.fetch("CRYSTAL_SPEC_COMPILER_BIN") do
  Path[Dir.current, ".build", "crystal"].to_s
end
COMPILER_CLI_SPEC_CACHE_DIR = File.join(SPEC_TEMPFILE_PATH, "compiler-cli-cache")

private CRYSTAL_DEFAULT_ENV = {"CRYSTAL_CACHE_DIR" => COMPILER_CLI_SPEC_CACHE_DIR}

def crystal(*args : String, env env_arg = nil)
  env = CRYSTAL_DEFAULT_ENV
  if env_arg
    env = env.merge(env_arg)
  end
  Process.capture_result(CRYSTAL_BIN, *args, env: env)
end

def fixture_path(name : String)
  File.expand_path(File.join(__DIR__, "fixtures", name))
end
