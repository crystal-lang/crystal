abstract class Crystal::EventLoop
  def self.backend_class
    {% if flag?(:wasi) %}
      Crystal::EventLoop::Wasi
    {% elsif flag?("evloop=io_uring") %}
      if Crystal::EventLoop::IoUring.supported?
        Crystal::EventLoop::IoUring
      else
        System.panic "io_uring_setup", Errno::ENOSYS
      end
    {% elsif flag?("evloop=libevent") %}
      Crystal::EventLoop::LibEvent
    {% elsif flag?("evloop=epoll") || flag?(:android) || flag?(:linux) || flag?(:solaris) %}
      # The native async solution on Solaris (Illumos) are Event Ports, but both
      # `epoll` and `timerfd` are supported, and the epoll event loop works.
      Crystal::EventLoop::Epoll
    {% elsif flag?("evloop=kqueue") || flag?(:darwin) || flag?(:bsd) %}
      Crystal::EventLoop::Kqueue
    {% elsif flag?(:win32) %}
      Crystal::EventLoop::IOCP
    {% else %}
      {% raise "Event loop not supported" %}
    {% end %}
  end

  # Creates an event loop instance.
  #
  # The *parallelism* arg is informational. It reports how many schedulers are
  # expected to register with the event loop instance. Because schedulers are
  # dynamically started and execution contexts can be resized, more or less
  # schedulers may really register in practice.
  def self.create(parallelism : Int32 = 1) : self
    backend_class.new(parallelism)
  end

  def self.default_file_blocking? : Bool
    backend_class.default_file_blocking?
  end

  def self.default_socket_blocking? : Bool
    backend_class.default_socket_blocking?
  end

  @[AlwaysInline]
  def self.current : self
    {% if !flag?(:without_mt) %}
      Fiber::ExecutionContext.current.event_loop
    {% else %}
      Crystal::Scheduler.event_loop
    {% end %}
  end

  @[AlwaysInline]
  def self.current? : self | Nil
    {% if !flag?(:without_mt) %}
      Fiber::ExecutionContext.current?.try(&.event_loop)
    {% else %}
      Crystal::Scheduler.event_loop?
    {% end %}
  end

  # Runs the loop.
  #
  # Returns immediately if events are activable. Set `blocking` to false to
  # return immediately if there are no activable events; set it to true to wait
  # for activable events, which will block the current thread until then.
  #
  # Returns `true` on normal returns (e.g. has activated events, has pending
  # events but blocking was false) and `false` when there are no registered
  # events.
  abstract def run(blocking : Bool) : Bool

  {% unless flag?(:without_mt) %}
    # Same as `#run` but collects runnable fibers into *queue* instead of
    # enqueueing in parallel, so the caller is responsible and in control for
    # when and how the fibers will be enqueued.
    abstract def run(blocking : Bool, & : Fiber ->) : Nil

    # Tries to lock the event loop and yields if the lock was acquired. Must
    # unlock before returning. Returns true if the lock was acquired, false
    # otherwise.
    #
    # Only needed when there should be a single scheduler running the event loop
    # at any time (e.g. epoll, kqueue and IOCP). Can be a NOOP that always
    # yields and returns true (io_uring).
    abstract def lock?(&) : Bool

    # Same as `#interrupt` but returns true if a running event loop has likely
    # been interrupted, and false otherwise.
    abstract def interrupt? : Bool

    # Called once before *scheduler* is started. Optional hook.
    def register(scheduler : Fiber::ExecutionContext::Scheduler, index : Int32) : Nil
    end

    # Called once before *scheduler* is shut down. Optional hook.
    def unregister(scheduler : Fiber::ExecutionContext::Scheduler) : Nil
    end

    # Called once before the current execution context is shut down.
    # Optional hook. Musn't raise.
    def close : Nil
    end
  {% end %}

  # Blocks the current scheduler until all the pending events have completed.
  # Must yield every runnable fiber.
  #
  # Optional.
  def drain(& : Fiber ->) : Nil
  end

  # Tells a blocking run loop to no longer wait for events to activate. It may
  # for example enqueue a NOOP event with an immediate (or past) timeout. Having
  # activated an event, the loop shall return, allowing the blocked thread to
  # continue.
  #
  # Should be a NOOP when the loop isn't running or is running in a nonblocking
  # mode.
  #
  # NOTE: we assume that multiple threads won't run the event loop at the same
  #       time in parallel, but this assumption may change in the future!
  abstract def interrupt : Nil

  # Suspend the current fiber for *duration*.
  abstract def sleep(duration : Time::Span) : Nil

  # Suspends the current fiber until the absolute *deadline* is reached (as per
  # the monotonic clock). Must resolve the timeout using `Fiber.try_cancel?` and
  # *token* before resuming the fiber.
  #
  # Returns true if the timer expired, false if it was canceled.
  abstract def timeout(deadline : Time::Instant, token : Fiber::CancelationToken) : Bool

  # Create a new resume event for a fiber.
  #
  # NOTE: optional.
  def create_resume_event(fiber : Fiber) : Event
    raise NotImplementedError.new("#{self.class.name}#create_resume_event(fiber)")
  end

  # Creates a timeout_event.
  abstract def create_timeout_event(fiber : Fiber) : Event

  module Event
    # Frees the event.
    abstract def free : Nil

    # Adds a new timeout to this event.
    abstract def add(timeout : Time::Span, timeout_select_action : Channel::TimeoutAction? = nil) : Nil
  end
end

require "./event_loop/file_descriptor"

abstract class Crystal::EventLoop
  # The FileDescriptor interface is always needed, so we include it right in
  # the main interface.
  include FileDescriptor

  # The socket module is empty by default and filled with abstract defs when
  # crystal/system/socket.cr is required.
  module Socket
  end

  include Socket
end

{% if flag?(:wasi) %}
  require "./event_loop/wasi"
{% elsif flag?("evloop=io_uring") %}
  require "./event_loop/io_uring"
{% elsif flag?("evloop=libevent") %}
  require "./event_loop/libevent"
{% elsif flag?("evloop=epoll") || flag?(:android) || flag?(:linux) || flag?(:solaris) %}
  require "./event_loop/epoll"
{% elsif flag?("evloop=kqueue") || flag?(:darwin) || flag?(:bsd) %}
  require "./event_loop/kqueue"
{% elsif flag?(:win32) %}
  require "./event_loop/iocp"
{% else %}
  {% raise "Event loop not supported" %}
{% end %}
