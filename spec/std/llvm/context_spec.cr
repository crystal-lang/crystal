require "spec"
require "llvm"
require "../../support/tempfile"

describe LLVM::Context do
  describe "#parse_ir" do
    it "takes ownership of the memory buffer" do
      with_tempfile("parse_ir.ll") do |path|
        File.write(path, "define i32 @foo() {\n  ret i32 1\n}\n")
        buf = LLVM::MemoryBuffer.from_file(path)

        mod = LLVM::Context.new.parse_ir(buf)
        mod.functions["foo"]?.should_not be_nil

        # LLVM has disposed the buffer already, so the finalizer must not
        expect_raises(Exception, "already taken") do
          buf.take_ownership { raise "already taken" }
        end
      end
    end

    it "takes ownership of the memory buffer if the IR is invalid" do
      with_tempfile("parse_ir_invalid.ll") do |path|
        File.write(path, "define i32 @foo() {")
        buf = LLVM::MemoryBuffer.from_file(path)

        expect_raises(Exception, "parse_ir_invalid.ll") do
          LLVM::Context.new.parse_ir(buf)
        end
        expect_raises(Exception, "already taken") do
          buf.take_ownership { raise "already taken" }
        end
      end
    end
  end
end
