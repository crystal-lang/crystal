require "./spec_helper"
require "sync/condition_variable"
require "sync/mutex"
require "sync/rw_lock"

# Bare threads have no scheduler to suspend their fiber: the thread must wait.
#
# interpreter doesn't support threads yet (#14287)
{% unless flag?(:without_mt) %}
  pending_interpreted describe: "Sync from bare threads" do
    Sync::Type.each do |type|
      it "locks a #{type} mutex" do
        mutex = Sync::Mutex.new(type)
        counter = 0

        threads = Array.new(4) do
          Thread.new do
            5_000.times { mutex.synchronize { counter += 1 } }
          end
        end
        threads.each(&.join)

        counter.should eq(20_000)
      end
    end

    it "locks a mutex shared with fibers" do
      mutex = Sync::Mutex.new
      counter = 0
      wg = WaitGroup.new

      mutex.lock
      threads = Array.new(4) do
        Thread.new do
          1_000.times { mutex.synchronize { counter += 1 } }
        end
      end
      4.times do
        wg.spawn do
          1_000.times do
            mutex.synchronize { counter += 1 }
            Fiber.yield
          end
        end
      end
      mutex.unlock

      wg.wait
      threads.each(&.join)

      counter.should eq(8_000)
    end

    it "locks a rwlock" do
      lock = Sync::RWLock.new
      counter = 0

      threads = Array.new(4) do
        Thread.new do
          2_000.times do
            lock.write { counter += 1 }
            lock.read { counter }
          end
        end
      end
      threads.each(&.join)

      counter.should eq(8_000)
    end

    it "waits on a condition variable" do
      mutex = Sync::Mutex.new
      condition = Sync::ConditionVariable.new(mutex)
      waiting = done = 0

      threads = Array.new(4) do
        Thread.new do
          mutex.synchronize do
            waiting += 1
            condition.wait
            done += 1
          end
        end
      end
      Sync.eventually { mutex.synchronize { waiting.should eq(4) } }

      condition.signal
      condition.broadcast
      threads.each(&.join)

      done.should eq(4)
    end
  end
{% end %}
