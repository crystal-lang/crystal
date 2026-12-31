require "crystal/pointer_linked_list"

module Sync
  # :nodoc:
  struct Waiter
    enum Type
      Reader
      Writer
    end

    include Crystal::PointerLinkedList::Node

    property cv_mu : Pointer(MU)

    # The main fiber of a bare thread has no execution context, hence no
    # scheduler to suspend and enqueue the fiber. We suspend and resume the
    # thread instead.
    @thread : Thread?

    def initialize(@type : Type, @cv_mu : Pointer(MU) = Pointer(MU).null)
      # protects against spurious wakeups (invalid manual fiber enqueues) that
      # could lead to insert a waiter in the list a second time (oops) or keep
      # the waiter in the list while the caller returned
      @waiting = Atomic(Bool).new(true)
      @fiber = Fiber.current
      {% unless flag?(:without_mt) %}
        @thread = Thread.current unless @fiber.execution_context?
      {% end %}
    end

    def reader? : Bool
      @type.reader?
    end

    def writer? : Bool
      @type.writer?
    end

    def waiting! : Nil
      @waiting.set(true, :relaxed)
    end

    def wait : Nil
      # we could avoid suspending the fiber if @waiting is already true but
      # #wake ALWAYS enqueues the fiber, so #wait MUST suspend
      while true
        if thread = @thread
          thread.wait
        else
          Fiber.suspend
        end
        break unless @waiting.get(:relaxed)
      end
    end

    def wake : Nil
      @waiting.set(false, :relaxed)

      if thread = @thread
        thread.wake
      else
        @fiber.enqueue
      end
    end

    def linked? : Bool
      !@previous.null?
    end
  end
end
