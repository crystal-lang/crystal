require "crystal/system/thread_linked_list"
require "crystal/print_buffered"
require "./fiber/context"
require "./fiber/stack"

# :nodoc:
@[NoInline]
fun _fiber_get_stack_top : Void*
  dummy = uninitialized Int32
  pointerof(dummy).as(Void*)
end

# A `Fiber` is a light-weight execution unit managed by the Crystal runtime.
#
# It is conceptually similar to an operating system thread but with less
# overhead and completely internal to the Crystal process. The runtime includes
# a scheduler which schedules execution of fibers.
#
# A `Fiber` has a stack size of `8 MiB` which is usually also assigned
# to an operating system thread. But only `4KiB` are actually allocated at first
# so the memory footprint is very small.
#
# Communication between fibers is usually passed through `Channel`.
#
# ## Cooperative
#
# Fibers are cooperative. That means execution can only be drawn from a fiber
# when it offers it. It can't be interrupted in its execution at random.
# In order to make concurrency work, fibers must make sure to occasionally
# provide hooks for the scheduler to swap in other fibers.
# IO operations like reading from a file descriptor are natural implementations
# for this and the developer does not need to take further action on that. When
# IO access can't be served immediately by a buffer, the fiber will
# automatically wait and yield execution. When IO is ready it's going to be
# resumed through the event loop.
#
# When a computation-intensive task has none or only rare IO operations, a fiber
# should explicitly offer to yield execution from time to time using
# `Fiber.yield` to break up tight loops. The frequency of this call depends on
# the application and concurrency model.
#
# ## Event loop
#
# The event loop is responsible for keeping track of sleeping fibers waiting for
# notifications that IO is ready or a timeout reached. When a fiber can be woken,
# the event loop enqueues it in the scheduler
class Fiber
  @@fibers = uninitialized Thread::LinkedList(Fiber)

  protected def self.fibers : Thread::LinkedList(Fiber)
    @@fibers
  end

  # :nodoc:
  def self.init : Nil
    @@fibers = Thread::LinkedList(Fiber).new
  end

  @context : Context
  @stack : Stack

  # The thread that this is the main fiber of.
  @thread : Thread?

  # The name of the fiber, used as internal reference.
  property name : String?

  @alive = true

  # :nodoc:
  property next : Fiber?

  # :nodoc:
  property previous : Fiber?

  {% unless flag?(:without_mt) %}
    property! execution_context : ExecutionContext
  {% end %}

  # :nodoc:
  property list_next : Fiber?

  # :nodoc:
  def self.inactive(fiber : Fiber)
    fibers.delete(fiber)
  end

  # :nodoc:
  def self.unsafe_each(&)
    # nothing to iterate when @@fibers is nil + don't lazily allocate in a
    # method called from a GC collection callback!
    @@fibers.try(&.unsafe_each { |fiber| yield fiber })
  end

  # :nodoc:
  def self.each(&)
    fibers.each { |fiber| yield fiber }
  end

  {% begin %}
  # Creates a new `Fiber` instance.
  #
  # When the fiber is executed, it runs *proc* in its context.
  #
  # *name* is an optional and used only as an internal reference.
  def self.new(name : String? = nil, {% unless flag?(:without_mt) %}execution_context : ExecutionContext = ExecutionContext.current,{% end %} &proc : ->) : self
    stack =
      {% if flag?(:interpreted) %}
        # the interpreter is managing the stacks
        Stack.new(Pointer(Void).null, Pointer(Void).null)
      {% elsif !flag?(:without_mt) %}
        execution_context.stack_pool.checkout
      {% else %}
        Crystal::Scheduler.stack_pool.checkout
      {% end %}
    new(name, stack, {% unless flag?(:without_mt) %}execution_context,{% end %} &proc)
  end

  # :nodoc:
  def initialize(@name : String?, @stack : Stack, {% unless flag?(:without_mt) %}@execution_context : ExecutionContext = ExecutionContext.current,{% end %} &@proc : ->)
    @context = Context.new

    fiber_main = ->(f : Fiber) { f.run }
    stack_ptr = @stack.first_addressable_pointer
    makecontext(stack_ptr, fiber_main)

    Fiber.fibers.push(self)
  end
  {% end %}

  {% unless flag?(:without_mt) %}
    # :nodoc:
    #
    # Internal constructor for running the main user code in a new fiber. No
    # execution context (yet).
    def initialize(@proc : ->)
      @context = Context.new

      pointer = Crystal::System::Fiber.allocate_stack(StackPool::STACK_SIZE, protect: true)
      @stack = Stack.new(pointer, StackPool::STACK_SIZE, reusable: true)

      fiber_main = ->(f : Fiber) { f.run }
      stack_ptr = @stack.first_addressable_pointer
      makecontext(stack_ptr, fiber_main)

      @name = "main_user_code"

      Fiber.fibers.push(self)
    end
  {% end %}

  # :nodoc:
  def initialize(stack : Void*, @thread)
    @proc = Proc(Nil).new { }

    # TODO: should creating a new context for the main fiber also be platform specific?
    # It's the same for all platforms except for the interpreted mode.
    @context =
      {% if flag?(:interpreted) %}
        # In interpreted mode the stack_top variable actually points to a fiber
        Context.new(Crystal::Interpreter.current_fiber)
      {% else %}
        Context.new(_fiber_get_stack_top)
      {% end %}

    thread.gc_thread_handler, stack_bottom = GC.current_thread_stack_bottom
    @stack = Stack.new(stack, stack_bottom)

    @name = "main"

    Fiber.fibers.push(self)

    # we don't initialize @execution_context here (we may not have an execution
    # context yet), and we can't detect ExecutionContext.current (we may reach
    # an infinite recursion).
  end

  # :nodoc:
  def run
    GC.unlock_read

    @proc.call
  rescue ex
    if name = @name
      Crystal.print_buffered("Unhandled exception in spawn(name: %s)", name, exception: ex, to: STDERR)
    else
      Crystal.print_buffered("Unhandled exception in spawn", exception: ex, to: STDERR)
    end
  ensure
    # Remove the current fiber from the linked list
    Fiber.inactive(self)

    # Additional cleanup (avoid stale references)
    @exec_recursive_hash = nil
    @exec_recursive_clone_hash = nil

    @alive = false

    # the interpreter is managing the stacks
    {% unless flag?(:interpreted) %}
      {% if !flag?(:without_mt) %}
        # do not prematurely release the stack before we switch to another fiber
        if stack = Thread.current.dying_fiber(self)
          # we can however release the stack of a previously dying fiber (we
          # since swapped context)
          if stack_pool = execution_context.stack_pool?
            stack_pool.release(stack)
          else
            Crystal::System::Fiber.free_stack(stack.pointer, stack.size)
          end
        end
      {% else %}
        Crystal::Scheduler.stack_pool.release(@stack)
      {% end %}
    {% end %}

    Fiber.suspend
  end

  # Returns the current fiber.
  def self.current : Fiber
    Thread.current.current_fiber
  end

  # :nodoc:
  def self.current? : Fiber?
    Thread.current?.try &.current_fiber?
  end

  # The fiber's proc is currently running or didn't fully save its context. The
  # fiber can't be resumed.
  def running? : Bool
    @context.resumable == 0
  end

  # The fiber's proc is currently not running and fully saved its context. The
  # fiber can be resumed safely.
  def resumable? : Bool
    @context.resumable == 1
  end

  # The fiber's proc has terminated, and the fiber is now considered dead. The
  # fiber is impossible to resume, ever.
  def dead? : Bool
    !@alive
  end

  # Immediately resumes execution of this fiber.
  #
  # There are no provisions for resuming the current fiber (where this
  # method is called). Unless it is explicitly added for rescheduling (for
  # example using `#enqueue`) the current fiber won't ever reach any instructions
  # after the call to this method.
  #
  # ```
  # fiber = Fiber.new do
  #   puts "in fiber"
  # end
  # fiber.resume
  # puts "never reached"
  # ```
  def resume : Nil
    {% if !flag?(:without_mt) %}
      ExecutionContext.resume(self)
    {% else %}
      Crystal::Scheduler.resume(self)
    {% end %}
  end

  # Adds this fiber to the scheduler's runnables queue for the current thread.
  #
  # This signals to the scheduler that the fiber is eligible for being resumed
  # the next time it has the opportunity to reschedule to another fiber. There
  # are no guarantees when that will happen.
  def enqueue : Nil
    {% if !flag?(:without_mt) %}
      execution_context.enqueue(self)
    {% else %}
      Crystal::Scheduler.enqueue(self)
    {% end %}
  end

  # :nodoc:
  struct CancelationToken
    protected getter value : UInt32

    protected def initialize(@value : UInt32)
    end

    # Can be used to avoid a nilable token. It will never resolve.
    def self.unarmed : self
      new(0_u32)
    end

    def unarmed? : Bool
      @value.zero?
    end
  end

  # :nodoc:
  enum TimeoutResult
    EXPIRED
    CANCELED
  end

  # :nodoc:
  def self.timeout(duration : Time::Span, token : CancelationToken) : TimeoutResult
    timeout(Time.instant + duration, token)
  end

  # :nodoc:
  def self.timeout(deadline : Time::Instant, token : CancelationToken) : TimeoutResult
    raise ArgumentError.new("Timeout requires an armed cancelation token") if token.unarmed?

    expired = Crystal::EventLoop.current.timeout(deadline, token)
    expired ? TimeoutResult::EXPIRED : TimeoutResult::CANCELED
  end

  private CANCELATION_FLAG    = 1_u32 # bit 1 states if the timeout is set or unset
  private CANCELATION_COUNTER = 2_u32 # bits 2..32 is a counter to avoid ABA issues
  @cancelation = Atomic(UInt32).new(0_u32)

  # :nodoc:
  #
  # Creates a new cancelation token.
  # Invalidates all previously created cancelation tokens.
  def arm_cancelation : CancelationToken
    # Increments the counter to avoid ABA issues with parallel threads trying to
    # resolve the timer while the timer was unset then set again (new timer).
    # Since the current fiber is the only one that can set the timer, we can
    # merely set the atomic (no need for CAS).
    value = (@cancelation.get(:relaxed) | CANCELATION_FLAG) &+ CANCELATION_COUNTER
    @cancelation.set(value, :relaxed)
    CancelationToken.new(value)
  end

  # :nodoc:
  #
  # Tries to resolve the cancelation previously armed on `Fiber` using the
  # cancelation *token* created by `#arm_cancelation`.
  #
  # Returns `true` on success; the caller owns the fiber and must eventually
  # enqueue it. Failing to do so means that the fiber will never be resumed.
  #
  # Returns `false` on failure; the caller must skip the fiber. Trying to
  # enqueue the fiber would lead to resume the fiber twice!
  def try_cancel?(token : CancelationToken) : Bool
    return false if token.unarmed?

    _, success = @cancelation.compare_and_set(token.value, token.value & ~CANCELATION_FLAG, :relaxed, :relaxed)
    success
  end

  # Yields to the scheduler and allows it to swap execution to other
  # waiting fibers.
  #
  # This is equivalent to `sleep 0.seconds`. It gives the scheduler an option
  # to interrupt the current fiber's execution. If no other fibers are ready to
  # be resumed, it immediately resumes the current fiber.
  #
  # This method is particularly useful to break up tight loops which are only
  # computation intensive and don't offer natural opportunities for swapping
  # fibers as with IO operations.
  #
  # ```
  # counter = 0
  # spawn name: "status" do
  #   loop do
  #     puts "Status: #{counter}"
  #     sleep(2.seconds)
  #   end
  # end
  #
  # while counter < Int32::MAX
  #   counter += 1
  #   if counter % 1_000_000 == 0
  #     # Without this, there would never be an opportunity to resume the status fiber
  #     Fiber.yield
  #   end
  # end
  # ```
  def self.yield : Nil
    Crystal.trace :sched, "yield"

    # TODO: Fiber switching and evloop for wasm32
    {% unless flag?(:wasi) %}
      Crystal::EventLoop.current.sleep(0.seconds)
    {% end %}
  end

  # Suspends execution of the current fiber indefinitely.
  #
  # Unlike `Fiber.yield` the current fiber is not automatically
  # reenqueued and can only be resumed with an explicit call to `#enqueue`.
  #
  # This is equivalent to `sleep` without a time.
  #
  # This method is meant to be used in concurrency primitives. It's particularly
  # useful if the fiber needs to wait  for something to happen (for example an IO
  # event, a message is ready in a channel, etc.) which triggers a re-enqueue.
  def self.suspend : Nil
    {% if !flag?(:without_mt) %}
      ExecutionContext.reschedule
    {% else %}
      Crystal::Scheduler.reschedule
    {% end %}
  end

  # :nodoc:
  #
  # Same as `.suspend` but also supports bare threads: their main fiber has no
  # execution context, hence no scheduler to suspend the fiber, so we suspend
  # the thread instead.
  #
  # The fiber must be resumed with `#unpark`.
  def self.park : Nil
    {% unless flag?(:without_mt) %}
      return Thread.current.wait if current.bare_thread?
    {% end %}
    suspend
  end

  # :nodoc:
  #
  # Same as `#enqueue` but also resumes the thread of a fiber that `.park`
  # suspended in a bare thread.
  def unpark : Nil
    {% unless flag?(:without_mt) %}
      if thread = bare_thread?
        return thread.wake
      end
    {% end %}
    enqueue
  end

  {% unless flag?(:without_mt) %}
    # :nodoc:
    #
    # Returns the thread when there is no execution context to run the fiber.
    def bare_thread? : Thread?
      @thread unless @execution_context
    end
  {% end %}

  # :nodoc:
  def self.syscall(&)
    {% if !flag?(:without_mt) %}
      ExecutionContext::Scheduler.current.syscall { yield }
    {% else %}
      yield
    {% end %}
  end

  def to_s(io : IO) : Nil
    io << "#<" << self.class.name << ":0x"
    object_id.to_s(io, 16)
    if name = @name
      io << ": " << name
    end
    io << '>'
  end

  def inspect(io : IO) : Nil
    to_s(io)
  end

  # :nodoc:
  def push_gc_roots : Nil
    # Push the used section of the stack
    GC.push_stack @context.stack_top, @stack.bottom
  end

  # :nodoc:
  #
  # See `Reference#exec_recursive` for details.
  def exec_recursive_hash
    @exec_recursive_hash ||= Hash({UInt64, Symbol}, Nil).new
  end

  # :nodoc:
  #
  # See `Reference#exec_recursive_clone` for details.
  def exec_recursive_clone_hash
    @exec_recursive_clone_hash ||= Hash(UInt64, UInt64).new
  end
end
