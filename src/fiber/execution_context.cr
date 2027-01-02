require "../crystal/event_loop"
require "../crystal/system/thread"
require "../crystal/system/thread_linked_list"
require "../fiber"
require "./stack_pool"
require "./execution_context/*"

{% raise "ERROR: execution contexts are incompatible with the 'without_mt' compilation flag" if flag?(:without_mt) %}

# An execution context creates and manages a dedicated pool of one or more
# schedulers where fibers will be running in. Each context manages the rules to
# run, suspend and swap fibers internally.
#
# An execution context groups fibers together. Instead of associating a fiber to
# a specific system thread, we associate a fiber to an execution context,
# abstracting which system thread(s) the fibers will run on.
#
# Applications can create any number of execution contexts in parallel. Fibers
# running in any context can communicate and synchronize with any other fiber
# running in any context through the usual synchronization primitives such as
# `Channel`, `WaitGroup` or `Sync`.
#
# When spawning a fiber with `::spawn`, it spawns into the execution context of
# the current fiber, so child fibers execute in the same context as their
# parent, unless told otherwise (see `ExecutionContext#spawn`).
#
# Fibers are scoped to the execution context they are spawned into. Once
# spawned, a fiber cannot _move_ to another execution context, and is always
# resumed in the same execution context.
#
# ## Context types
#
# The standard library provides a number of execution context implementations
# for common use cases.
#
# * `ExecutionContext::Concurrent`: Fully concurrent with limited parallelism.
#
#   Fibers run concurrently to each other, never in parallel (only one fiber at
#   a time). They can use simpler and faster synchronization primitives
#   internally (no atomics, limited thread safety), however communication with
#   fibers in other contexts must be safe (e.g. `Channel,  `Sync`, ...). A
#   blocking fiber blocks the entire thread and all other fibers in the context.
#
# * `ExecutionContext::Parallel`: Fully concurrent, fully parallel.
#
#   Fibers running in this context can be resumed by multiple system threads in
#   this context. They run concurrently and in parallel to each other (multiple
#   fibers at a time), in addition to running in parallel to any fibers in other
#   contexts. Schedulers steal work from each other. The parallelism can grow
#   and shrink dynamically.
#
# * `ExecutionContext::Isolated`: Single fiber in a single system thread without
#   concurrency.
#
#   This is useful for tasks that can block thread execution for a long time
#   (e.g. CPU heavy computation) or must be reactive (e.g. a GUI or game loop).
#   The event-loop works normally and so does communication and synchronization
#   with fibers in other contexts (`Channel`, `WaitGroup`, `Sync`, ...). When
#   the fiber needs to wait, it pauses the thread.
#
# Again, any number of execution contexts can be created (as far as the computer
# can physically allow). An advantage of starting execution contexts is that it
# creates execution boundaries, the OS thread scheduler can for example preempt
# a system thread, allowing fibers in other system threads to run.
#
# ## The default execution context
#
# The Crystal runtime starts a default execution context exposed as
# `Fiber::ExecutionContext.default`. This is where the main fiber is running,
# unless you isolated the main thread — see `.isolate_main_thread!`
#
# Its parallelism is set to 1 for backwards compatibility reasons; Crystal used
# to be single-threaded and concurrent only. You can increase the parallelism at
# any time using `Parallel#resize`, for example:
#
# ```
# count = Fiber::ExecutionContext.default_workers_count
# Fiber::ExecutionContext.default.resize(count)
# ```
#
# ## Relationship with system threads
#
# Execution contexts control when and how fibers run, and on which system thread
# they execute. The term *parallelism* is the maximum number of fibers that can
# run in parallel (maximum number of schedulers) but there can be less or more
# system threads running in practice, for example when a fiber is blocked on a
# syscall.
#
# There are no guarantees on how a fiber will run on system threads. A fiber can
# start in thread A, then be resumed and terminated on thread A, B or C. This is
# true for both the `Parallel` and `Concurrent` contexts.
#
# Notable exception: `Isolated` guarantees that its fiber will always run on the
# same system thread. During its lifetime, the fiber owns the thread, but only
# for the fiber's lifetime.
#
# Threads are kept in a thread pool: threads can be started, attached and
# detached from any context at any time. Threads can be detached from a context
# and reattached to the same execution context or to another one (`Concurrent`,
# `Parallel` or `Isolated`).
module Fiber::ExecutionContext
  @@thread_pool = uninitialized ThreadPool
  @@default : ExecutionContext::Parallel?

  # Instead of executing the main fiber inside the default execution context,
  # the main fiber will be isolated to the main OS thread.
  #
  # Some external libraries and OS features require interactions to always be
  # by the same thread. `Isolated` is the usual solution, but in some cases
  # the interaction is expected to happen from the main thread only. A notable
  # example is AppKit on macOS.
  #
  # The default execution context is still started and fibers spawned by the
  # main fiber run inside it.
  #
  # See `Isolated` for more details on isolated contexts.
  macro isolate_main_thread!
    {% unless ::Fiber::ExecutionContext.has_constant?(:ISOLATE_MAIN_THREAD) %}
      # :nodoc:
      ::Fiber::ExecutionContext::ISOLATE_MAIN_THREAD = true
    {% end %}
  end

  # :nodoc:
  def self.thread_pool : ThreadPool
    @@thread_pool
  end

  # Returns the default `ExecutionContext` for the process, automatically
  # started when the program started.
  #
  # The default execution context is currently `Parallel` but only starts with
  # parallelism set to 1. The parallelism can be changed using
  # `Parallel#resize`.
  @[AlwaysInline]
  def self.default : ExecutionContext::Parallel
    @@default.not_nil!("expected default execution context to have been setup")
  end

  # :nodoc:
  def self.wake_monitor : Nil
    monitor = @@monitor.not_nil!("expected execution context monitor to have been setup")
    monitor.wake
  end

  # :nodoc:
  def self.init : Nil
    @@thread_pool = ThreadPool.new
  end

  # :nodoc:
  def self.init_default_context : Nil
    @@monitor = Monitor.new
    @@default = default_context = Parallel.default(1)

    {% if ExecutionContext.has_constant?(:ISOLATE_MAIN_THREAD) %}
      Fiber.current.execution_context = Isolated.main
    {% else %}
      Fiber.current.execution_context = default_context
    {% end %}
  end

  # Returns the default maximum parallelism. Can be used to resize the default
  # parallel execution context for example.
  #
  # Respects the `CRYSTAL_WORKERS` environment variable if present and valid,
  # and otherwise defaults to the number of logical CPUs available to the
  # process or on the computer.
  def self.default_workers_count : Int32
    count = ENV["CRYSTAL_WORKERS"]?.try(&.to_i?) || -1
    count = Crystal::System.effective_cpu_count.to_i if count == -1
    count = System.cpu_count.to_i if count == -1
    # TODO: query for CPU limits (e.g. linux/cgroup, freebsd/rctl, ...)

    # always report at least 1 worker
    count.clamp(1..)
  end

  # :nodoc:
  protected class_getter execution_contexts = Crystal::System::Thread::LinkedList(ExecutionContext).new

  # :nodoc:
  property next : ExecutionContext?

  # :nodoc:
  property previous : ExecutionContext?

  # :nodoc:
  def self.unsafe_each(&) : Nil
    @@execution_contexts.try(&.unsafe_each { |execution_context| yield execution_context })
  end

  # Iterates all execution contexts.
  def self.each(&) : Nil
    execution_contexts.each { |execution_context| yield execution_context }
  end

  # Returns the `ExecutionContext` the current fiber is running in.
  @[AlwaysInline]
  def self.current : ExecutionContext
    Crystal::System::Thread.current.execution_context
  end

  def self.current? : ExecutionContext?
    Crystal::System::Thread.current?.try(&.execution_context?)
  end

  # :nodoc:
  #
  # Tells the current scheduler to suspend the current fiber and resume the
  # next runnable fiber. The current fiber will never be resumed; you're
  # responsible to reenqueue it.
  #
  # This method is safe as it only operates on the current `ExecutionContext`
  # and `Scheduler`.
  @[AlwaysInline]
  def self.reschedule : Nil
    Scheduler.current.reschedule
  end

  # :nodoc:
  #
  # Tells the current scheduler to suspend the current fiber and to resume
  # *fiber* instead. The current fiber will never be resumed; you're responsible
  # to reenqueue it.
  #
  # Raises `RuntimeError` if the fiber doesn't belong to the current execution
  # context.
  #
  # This method is safe as it only operates on the current `ExecutionContext`
  # and `Scheduler`.
  def self.resume(fiber : Fiber) : Nil
    if fiber.execution_context == current
      Scheduler.current.resume(fiber)
    else
      raise RuntimeError.new("Can't resume fiber from #{fiber.execution_context} into #{current}")
    end
  end

  # Creates a new fiber then enqueues it to the execution context.
  #
  # May be called from any `ExecutionContext` (i.e. must be thread-safe).
  def spawn(*, name : String? = nil, &block : ->) : Fiber
    Fiber.new(name, self, &block).tap { |fiber| enqueue(fiber) }
  end

  # :nodoc:
  #
  # Legacy support for the `same_thread` argument. Each execution context may
  # decide to support it or not (e.g. a single threaded context can accept it).
  abstract def spawn(*, name : String? = nil, same_thread : Bool, &block : ->) : Fiber

  # :nodoc:
  abstract def stack_pool : Fiber::StackPool

  # :nodoc:
  abstract def stack_pool? : Fiber::StackPool?

  # :nodoc:
  abstract def event_loop : Crystal::EventLoop

  # :nodoc:
  #
  # Enqueues a fiber to be resumed inside the execution context. Implementations
  # may check if *self* is the current context and assume a local scheduler
  # enqueue.
  #
  # May be called from any ExecutionContext (i.e. must be thread-safe). May also
  # be called from bare threads (outside of an ExecutionContext).
  abstract def enqueue(fiber : Fiber) : Nil

  # :nodoc:
  #
  # Identical to `#enqueue` but the enqueue musn't check whether *self* is the
  # current context and always enqueue as if called by an external context or
  # bare thread.
  #
  # Called for example by threads with their scheduler detached (or currently
  # being detached in parallel) to enqueue the current fiber after a blocking
  # syscall returned. See `Scheduler#syscall`.
  abstract def external_enqueue(fiber : Fiber) : Nil
end
