require "./spec_helper"

describe "`crystal build`" do
  it "builds hello world with empty prelude" do
    with_temp_executable "hello-world" do |output_path|
      fixture = fixture_path("empty-hello-world.cr")

      # Build the program
      crystal("build", "--prelude=empty", "-o", output_path, fixture)
        .should(be_success)

      File::Info.executable?(output_path).should be_true

      # Run the built program
      Process.capture_result(output_path)
        .should(be_success)
        .output.should(eq("hello world\n"))
    end
  end

  it "builds hello world in release mode" do
    with_temp_executable "hello-world-release" do |output_path|
      fixture = fixture_path("hello-world.cr")

      crystal("build", "--release", "-o", output_path, fixture)
        .should(be_success)

      File::Info.executable?(output_path).should be_true

      Process.capture_result(output_path)
        .should(be_success)
        .output.should(eq("hello world\n"))
    end
  end

  it "syntax error" do
    crystal("build", fixture_path("syntax-error.cr.txt"))
      .should(be_failure(1))
      .error.should(contain("Error: Unterminated string literal"))
  end

  it "semantic error" do
    crystal("build", fixture_path("semantic-error.cr"))
      .should(be_failure(1))
      .error.should(contain("Error: undefined method 'frobulate' for Int32"))
  end

  it "reports object file reuse with --stats" do
    with_tempdir("build-stats", chdir: false) do |dir|
      args = {"build", "--prelude=empty", "--stats", "-o", dir, fixture_path("empty-hello-world.cr")}
      env = {"CRYSTAL_CACHE_DIR" => File.join(dir, "cache")}

      crystal(*args, env: env)
        .should(be_success)
        .output.should(contain("no previous .o files were reused"))

      crystal(*args, env: env)
        .should(be_success)
        .output.should(contain("all previous .o files were reused"))
    end
  end

  it "cross-compiles with explicit output filename" do
    with_tempfile "hello-world.o" do |output_path|
      fixture = fixture_path("empty-hello-world.cr")

      crystal("build", "--prelude=empty", "--cross-compile", "-o", output_path, fixture)
        .should(be_success)

      File.exists?(output_path).should be_true
      File::Info.executable?(output_path).should be_false
    end
  end
end
