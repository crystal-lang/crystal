require "./spec_helper"
require "../support/thread"

# interpreter doesn't support threads yet (#14287)
pending_interpreted describe: Crystal::System::Thread do
  it "allows passing an argumentless fun to execute" do
    a = 0
    thread = Crystal::System::Thread.new { a = 1; 10 }
    thread.join
    a.should eq(1)
  end

  it "raises inside thread and gets it on join" do
    thread = Crystal::System::Thread.new { raise "OH NO" }
    expect_raises Exception, "OH NO" do
      thread.join
    end
  end

  it "returns current thread object" do
    current = nil
    thread = Crystal::System::Thread.new { current = Crystal::System::Thread.current }
    thread.join
    current.should be(thread)
    current.should_not be(Crystal::System::Thread.current)
  ensure
    # avoids a "GC Warning: Finalization cycle" caused by *current*
    # referencing the thread itself, preventing the finalizer to run:
    current = nil
  end

  it "yields the processor" do
    done = false

    thread = Crystal::System::Thread.new do
      3.times { Crystal::System::Thread.yield }
      done = true
    end

    until done
      Crystal::System::Thread.yield
    end

    thread.join
  end

  it "names the thread" do
    {% if Fiber.has_constant?(:ExecutionContext) %}
      Crystal::System::Thread.current.name.should match(/DEFAULT-\d+/)
    {% else %}
      Crystal::System::Thread.current.name.should be_nil
    {% end %}

    name = nil
    thread = Crystal::System::Thread.new(name: "some-name") do
      name = Crystal::System::Thread.current.name
    end
    thread.name.should eq("some-name")

    thread.join
    name.should eq("some-name")
  end
end
