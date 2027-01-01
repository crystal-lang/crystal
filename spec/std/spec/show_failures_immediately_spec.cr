require "./spec_helper"

private SOURCE = <<-'CRYSTAL'
  require "spec"

  it "fails" do
    1.should eq 2
  end

  it "raises" do
    raise "boom"
  end

  it "runs after the failures" do
    puts "LAST EXAMPLE"
  end
  CRYSTAL

private def run_output(args)
  compile_and_run_source(SOURCE, flags: %w(--no-debug), runtime_args: args)[1]
end

describe Spec do
  describe "--show-failures-immediately" do
    it "prints each failure before the next example runs", tags: %w[slow] do
      output = run_output(%w(--show-failures-immediately --no-color))
      before, after = output.split("LAST EXAMPLE")

      before.should contain("Failure: fails")
      before.should contain("Expected: 2")
      before.should contain("Failure: raises")
      before.should contain("boom")
      after.should contain("Failures:")
      after.should contain("1) fails")
      after.should contain("2) raises")
    end

    it "is off by default", tags: %w[slow] do
      output = run_output(%w(--no-color))

      output.should_not contain("Failure: fails")
      output.should contain("1) fails")
    end

    it "does not change TAP output", tags: %w[slow] do
      output = run_output(%w(--show-failures-immediately --tap))

      output.should_not contain("Failure: fails")
    end
  end
end
