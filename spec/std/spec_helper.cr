require "spec"
require "../support/tempfile"
require "../support/fibers"
require "../support/win32"
require "../support/wasm32"
require "../support/interpreted"

STD_SPEC_CACHE_DIR = File.join(SPEC_TEMPFILE_PATH, "crystal-cache")

def datapath(*components)
  File.join("spec", "std", "data", *components)
end

def symlink_target(target, link)
  {% if flag?(:wasm32) %}
    # WASI rejects absolute symlinks that cross preopened directory boundaries.
    base = Dir.current
    Path[target].expand(base).relative_to(Path[link].expand(base).parent).to_s
  {% else %}
    target
  {% end %}
end

private class Witness
  @checked = false

  def check
    @checked = true
  end

  def checked?
    @checked
  end
end

def spawn_and_wait(before : Proc(_), file = __FILE__, line = __LINE__, &block)
  spawn_and_check(before, file, line) do |w|
    block.call
    w.check
  end
end

def spawn_and_check(before : Proc(_), file = __FILE__, line = __LINE__, &block : Witness -> _)
  done = Channel(Exception?).new
  w = Witness.new

  # State of the "before" filter:
  # 0 - not started
  # 1 - started
  # 2 - completed
  x = Atomic(Int32).new(0)

  before_fiber = spawn do
    x.set(1)

    # This is a workaround to ensure the "before" fiber
    # is unscheduled. Otherwise it might stay alive running the event loop
    {% begin %}
      spawn do
        while x.get != 2
          Fiber.yield
        end
      end
    {% end %}

    before.call
    x.set(2)
  end

  spawn do
    # Wait until the "before" fiber starts
    while x.get == 0
      Fiber.yield
    end

    # Now wait until the "before" fiber is blocked
    wait_until_blocked before_fiber
    block.call w

    done.send nil
  rescue e
    done.send e
  end

  ex = done.receive
  raise ex if ex
  unless w.checked?
    fail "Failed to stress expected path", file, line
  end
end

def compile_file(source_file, *, bin_name = "executable_file", flags = %w(), file = __FILE__, &)
  with_temp_executable(bin_name, file: file) do |executable_file|
    compiler = ENV["CRYSTAL_SPEC_COMPILER_BIN"]? || "bin/crystal"
    args = ["build"] + flags + ["-o", executable_file, source_file]
    output = IO::Memory.new
    status = Process.run(compiler, args, env: {
      "CRYSTAL_PATH"         => Crystal::PATH,
      "CRYSTAL_LIBRARY_PATH" => Crystal::LIBRARY_PATH,
      "CRYSTAL_CACHE_DIR"    => STD_SPEC_CACHE_DIR,
    }, output: output, error: output)

    unless status.success?
      fail "Compiler command `#{compiler} #{args.join(" ")}` failed with status #{status}.#{"\n" if output}#{output}"
    end

    File.exists?(executable_file).should be_true

    yield executable_file
  end
end

def assert_compile_error(source, expected_error, *, flags = %w(), file = __FILE__, line = __LINE__)
  with_tempfile("source_file", file: file) do |source_file|
    File.write(source_file, source)

    bin_name = "executable_file"
    with_temp_executable(bin_name, file: file) do |executable_file|
      compiler = ENV["CRYSTAL_SPEC_COMPILER_BIN"]? || "bin/crystal"
      args = ["build"] + flags + ["-o", executable_file, source_file]
      output = IO::Memory.new
      status = Process.run(compiler, args, env: {
        "CRYSTAL_PATH"         => Crystal::PATH,
        "CRYSTAL_LIBRARY_PATH" => Crystal::LIBRARY_PATH,
        "CRYSTAL_CACHE_DIR"    => STD_SPEC_CACHE_DIR,
        "NO_COLOR"             => "1",
      }, output: output, error: output)

      output.to_s.should contain(expected_error)

      status.success?.should be_false
      File.exists?(executable_file).should be_false
    end
  end
end

def compile_source(source, flags = %w(), file = __FILE__, &)
  with_tempfile("source_file", file: file) do |source_file|
    File.write(source_file, source)
    compile_file(source_file, flags: flags, file: file) do |executable_file|
      yield executable_file
    end
  end
end

def compile_and_run_file(source_file, flags = %w(), runtime_args = %w(), file = __FILE__)
  output, error = IO::Memory.new, IO::Memory.new
  status =
    {% if flag?(:interpreted) %}
      compiler = ENV["CRYSTAL_SPEC_COMPILER_BIN"]? || Process.executable_path.not_nil!
      interpreter_flags = flags.reject { |flag| flag.in?("--debug", "--no-debug", "--release") }
      Process.run(compiler, ["i"] + interpreter_flags + [source_file, "--"] + runtime_args, env: {
        "SPEC_SPLIT"           => nil,
        "CRYSTAL_PATH"         => Crystal::PATH,
        "CRYSTAL_LIBRARY_PATH" => Crystal::LIBRARY_PATH,
        "CRYSTAL_CACHE_DIR"    => STD_SPEC_CACHE_DIR,
      }, output: output, error: error)
    {% else %}
      compile_file(source_file, flags: flags, file: file) do |executable_file|
        {% if flag?(:wasm32) %}
          pending! "Executing a process is not supported on this platform"
        {% end %}
        Process.run executable_file, args: runtime_args, env: {"SPEC_SPLIT" => nil}, output: output, error: error
      end
    {% end %}

  {status, output.to_s, error.to_s}
end

def compile_and_run_source(source, flags = %w(), runtime_args = %w(), file = __FILE__)
  with_tempfile("source_file", file: file) do |source_file|
    File.write(source_file, source)
    compile_and_run_file(source_file, flags, runtime_args, file: file)
  end
end

def compile_and_run_source_with_c(c_code, crystal_code, flags = %w(--debug), file = __FILE__, &)
  with_temp_c_object_file(c_code, file: file) do |o_filename|
    yield compile_and_run_source(%(
    require "prelude"

    @[Link(ldflags: #{o_filename.inspect})]
    #{crystal_code}
    ), flags: flags, file: file)
  end
end
