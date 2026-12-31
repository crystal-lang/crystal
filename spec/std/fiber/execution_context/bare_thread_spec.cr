{% skip_file if flag?(:without_mt) %}
require "../../spec_helper"

private def expect_bare_thread_error(&block : ->)
  Thread.new do
    expect_raises(RuntimeError, "Can't run fibers or wait for events in a thread without an execution context") do
      block.call
    end
  end.join
end

# interpreter doesn't support threads yet (#14287)
pending_interpreted describe: "Fiber::ExecutionContext in bare threads" do
  it ".current" do
    expect_bare_thread_error { Fiber::ExecutionContext.current }
  end

  it ".current?" do
    current = Fiber::ExecutionContext.current?
    Thread.new { current = Fiber::ExecutionContext.current? }.join
    current.should be_nil
  end

  it "can't spawn" do
    expect_bare_thread_error { spawn { } }
  end

  it "can't sleep, yield or suspend" do
    expect_bare_thread_error { sleep 1.millisecond }
    expect_bare_thread_error { Fiber.yield }
    expect_bare_thread_error { Fiber.suspend }
  end

  it "can't open files" do
    expect_bare_thread_error { File.open(__FILE__) { } }
  end

  it "can't write" do
    IO.pipe do |_, writer|
      expect_bare_thread_error { writer.write("foo".to_slice) }
    end
  end
end
