require "./mu"
require "./type"
require "./errors"
require "./lockable"
require "./deadlockable"

module Sync
  # A mutual exclusion lock to protect critical sections.
  #
  # A single fiber can acquire the lock at a time. No other fiber can acquire
  # the lock while a fiber holds it.
  #
  # This lock can for example be used to protect the access to some resources,
  # with the guarantee that only one section of code can ever read, write or
  # mutate said resources.
  #
  # With `:unchecked`, ownership checks are disabled. Relocking from the same
  # fiber can deadlock. Unlocking from a fiber that does not hold the lock is
  # invalid and raises an error.
  #
  # NOTE: Consider `Exclusive(T)` to protect a value `T` with a `Mutex`.
  class Mutex
    include Lockable
    include Deadlockable

    def initialize(@type : Type = :checked)
      @counter = 0
      @mu = MU.new
    end

    # Acquires the exclusive lock for the duration of the block. The lock will
    # be released automatically before returning, or if the block raises an
    # exception.
    def synchronize(& : -> _)
      lock
      begin
        yield
      ensure
        unlock
      end
    end

    # Acquires the exclusive lock.
    def lock : Nil
      if @mu.try_lock?
        set_owner unless @type.unchecked?
      elsif @type.unchecked?
        @mu.lock_slow
      else
        lock_slow
      end
    end

    private def lock_slow : Nil
      if owns_lock?
        raise Error::Deadlock.new(Fiber.current, self) unless @type.reentrant?
        @counter += 1
        return
      end

      @mu.lock_slow do
        {% unless flag?(:without_deadlock_detection) %} detect_deadlock! {% end %}
      end

      set_owner
    end

    # Releases the exclusive lock.
    def unlock : Nil
      unless @type.unchecked?
        unless owns_lock?
          message =
            if locked_by?
              "Can't unlock Sync::Mutex locked by another fiber"
            else
              "Can't unlock Sync::Mutex that isn't locked"
            end
          raise Error.new(message)
        end
        if @type.reentrant?
          return unless (@counter -= 1) == 0
        end
        unset_owner
      end
      @mu.unlock
    end

    protected def wait(cv : Pointer(CV)) : Nil
      around_wait { cv.value.wait pointerof(@mu) }
    end

    protected def wait(cv : Pointer(CV), deadline : Time::Instant) : Bool
      around_wait { cv.value.wait(pointerof(@mu), deadline) }
    end

    private def around_wait(&)
      counter = 1

      unless @type.unchecked?
        if @mu.held?
          raise Error.new("Can't unlock Sync::Mutex locked by another fiber") unless owns_lock?
          unset_owner
          counter, @counter = @counter, 0 if @type.reentrant?
        else
          raise Error.new("Can't unlock Sync::Mutex that isn't locked")
        end
      end

      result = yield

      unless @type.unchecked?
        set_owner(counter)
      end

      result
    end

    private def set_owner(counter = 1) : Nil
      set_owner(counter) { unlock }
    end

    # :nodoc:
    def dup
      {% raise "Can't dup {{@type}}" %}
    end
  end
end
