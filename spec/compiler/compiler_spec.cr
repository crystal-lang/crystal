require "../spec_helper"
require "./spec_helper"

describe "Compiler" do
  it "has a valid version" do
    SemanticVersion.parse(Crystal::Config.version)
  end

  it "compiles a file" do
    with_temp_executable "compiler_spec_output" do |path|
      Crystal::Command.run ["build"].concat(program_flags_options).concat([compiler_datapath("compiler_sample"), "-o", path])

      File.exists?(path).should be_true

      Process.capture(path).should eq("Hello!")
    end
  end

  it "runs subcommand in preference to a filename " do
    Dir.cd compiler_datapath do
      with_temp_executable "compiler_spec_output" do |path|
        Crystal::Command.run ["build"].concat(program_flags_options).concat(["compiler_sample", "-o", path])

        File.exists?(path).should be_true

        Process.capture(path).should eq("Hello!")
      end
    end
  end

  describe "cross-compile" do
    it "emits the object file to the exact `-o` path" do
      compiler = create_spec_compiler
      compiler.prelude = "empty"
      compiler.cross_compile = true
      compiler.codegen_target = Crystal::Codegen::Target.new("x86_64-windows-gnu")
      compiler.stdout = stdout = IO::Memory.new

      with_tempfile("cross-compile-output.foo") do |output_filename|
        # `Command#compile` assigns `emit_base_filename` the same way
        compiler.emit_base_filename = output_filename.rchop(File.extname(output_filename))
        compiler.compile [Compiler::Source.new("main.cr", "1")], output_filename

        File.exists?(output_filename).should be_true
        stdout.to_s.should contain "#{output_filename} -o"
      end
    end

    it "emits the object file to the `-o` path with the target's object extension" do
      compiler = create_spec_compiler
      compiler.prelude = "empty"
      compiler.cross_compile = true
      compiler.codegen_target = Crystal::Codegen::Target.new("x86_64-windows-gnu")
      compiler.stdout = stdout = IO::Memory.new

      with_tempfile("cross-compile-output.obj") do |output_filename|
        compiler.emit_base_filename = output_filename.rchop(File.extname(output_filename))
        compiler.compile [Compiler::Source.new("main.cr", "1")], output_filename

        File.exists?(output_filename).should be_true
        stdout.to_s.should contain "#{output_filename} -o"
      end
    end
  end
end
