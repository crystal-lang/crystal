# Crystal adaptation of "mu" from the "nsync" library with adaptations by
# Justine Alexandra Roberts Tunney in the "cosmopolitan" C library.
#
# Copyright 2016 Google Inc.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# References:
# - <https://github.com/google/nsync>
# - <https://github.com/jart/cosmopolitan/tree/master/third_party/nsync/>

require "./waiter"

module Sync
  # :nodoc:
  struct MU
    UNLOCKED         =   0_u32
    WLOCK            =   1_u32
    SPINLOCK         =   2_u32
    WAITING          =   4_u32
    WRITER_WAITING   =   8_u32
    LONG_WAIT        =  16_u32
    DESIGNATED_WAKER =  32_u32
    RLOCK            = 256_u32

    RMASK    = ~(RLOCK - 1_u32)
    ANY_LOCK = WLOCK | RMASK

    LONG_WAIT_THRESHOLD = 30

    def initialize
      @word = Atomic(UInt32).new(UNLOCKED)
      @waiters = Crystal::PointerLinkedList(Waiter).new
    end

    def synchronize(&) : Nil
      lock
      begin
        yield
      ensure
        unlock
      end
    end

    @[AlwaysInline]
    def try_lock? : Bool
      # uncontended
      word, success = @word.compare_and_set(UNLOCKED, WLOCK, :acquire, :relaxed)
      return true if success

      if (word & (ANY_LOCK | LONG_WAIT)) == 0
        # unlocked (no writer, no readers), no long waiter, try quick lock
        _, success = @word.compare_and_set(word, word + WLOCK, :acquire, :relaxed)
        success
      else
        false
      end
    end

    @[AlwaysInline]
    def try_rlock? : Bool
      # uncontended
      word, success = @word.compare_and_set(UNLOCKED, RLOCK, :acquire, :relaxed)
      return true if success

      if (word & (WLOCK | WRITER_WAITING | LONG_WAIT)) == 0
        # no locked writer, no writer waiting, no long waiter, try quick lock
        _, success = @word.compare_and_set(word, word + RLOCK, :acquire, :relaxed)
        success
      else
        false
      end
    end

    @[AlwaysInline]
    def lock : Nil
      unless try_lock?
        lock_slow
      end
    end

    @[AlwaysInline]
    def rlock : Nil
      unless try_rlock?
        rlock_slow
      end
    end

    @[NoInline]
    def lock_slow : Nil
      lock_slow { }
    end

    @[NoInline]
    def rlock_slow : Nil
      rlock_slow { }
    end

    def lock_slow(&before_suspend) : Nil
      waiter = Waiter.new(:writer)

      lock_slow_impl(pointerof(waiter),
        zero_to_acquire: ANY_LOCK,
        add_on_acquire: WLOCK,
        set_on_waiting: WRITER_WAITING,
        clear_on_acquire: WRITER_WAITING) { yield }
    end

    def rlock_slow(&before_suspend) : Nil
      waiter = Waiter.new(:reader)

      lock_slow_impl(pointerof(waiter),
        zero_to_acquire: WLOCK | WRITER_WAITING,
        add_on_acquire: RLOCK) { yield }
    end

    # Called from CV#wait after a cv waiter has been transferred to mu then
    # woken from mu. They must act as if they had always waited on mu (for
    # example a reader musn't fail to lock even if the WRITER_WAITING is set).
    protected def lock_slow(waiter : Pointer(Waiter), clear : UInt32)
      if waiter.value.writer?
        zero_to_acquire = ANY_LOCK
        add_on_acquire = WLOCK
        set_on_waiting = WRITER_WAITING
        clear_on_acquire = WRITER_WAITING
      else
        zero_to_acquire = WLOCK
        add_on_acquire = RLOCK
        set_on_waiting = 0_u32
        clear_on_acquire = 0_u32
      end
      lock_slow_impl(waiter, zero_to_acquire, add_on_acquire, set_on_waiting, clear_on_acquire, clear) { }
    end

    private def lock_slow_impl(waiter, zero_to_acquire, add_on_acquire, set_on_waiting = 0_u32, clear_on_acquire = 0_u32, clear = 0_u32, &before_suspend) : Nil
      long_wait = 0_u32
      zero_to_acquire |= LONG_WAIT
      set_on_waiting |= WAITING

      attempts = 0
      wait_count = 0

      while true
        word = @word.get(:relaxed)

        if (word & zero_to_acquire) == 0
          # unlocked, no long waiter, try to lock
          _, success = @word.compare_and_set(word, (word + add_on_acquire) & ~(long_wait | clear | clear_on_acquire), :acquire, :relaxed)
          return if success
        elsif (word & SPINLOCK) == 0
          # locked by another fiber or there is a long waiter, spinlock is
          # available, try to acquire spinlock
          _, success = @word.compare_and_set(word, (word | SPINLOCK | set_on_waiting | long_wait) & ~clear, :acquire, :relaxed)
          if success
            waiter.value.waiting!

            if wait_count == 0
              # first wait goes to the tail
              @waiters.push(waiter)
            else
              # subsequent ones go to the head
              @waiters.unshift(waiter)
            end
            release_spinlock

            begin
              yield
            rescue exception
              abort_wait(waiter)
              raise exception
            end

            # wait...
            waiter.value.wait
            # ...resumed

            attempts = 0
            wait_count += 1

            if wait_count == LONG_WAIT_THRESHOLD
              long_wait = LONG_WAIT
            end

            # woken fiber doesn't care about long wait or a writer waiting, and
            # must clear the designated waker flag
            zero_to_acquire &= ~(LONG_WAIT | WRITER_WAITING)
            clear = DESIGNATED_WAKER
          end
        end

        # yield the thread, not the fiber, because the above CAS are fighting
        # against fibers running in parallel threads, trying to (spin)lock /
        # unlock.
        attempts = Crystal::System::Thread.delay(attempts)
      end
    end

    protected def abort_wait(waiter) : Nil
      acquire_spinlock

      if waiter.value.linked?
        # waiter is still queued, cleanup
        @waiters.delete(waiter)
        release_spinlock
      else
        # waiter is a designated waker, act as one
        release_spinlock

        waiter.value.wait

        acquire_spinlock
        wake_waiters
      end
    end

    @[AlwaysInline]
    def unlock : Nil
      # uncontended
      word, success = @word.compare_and_set(WLOCK, UNLOCKED, :release, :relaxed)
      return if success

      # sanity check
      if (word & WLOCK) == 0
        raise RuntimeError.new("Can't unlock Sync::MU that isn't held")
      end

      if (word & WAITING) == 0 || (word & DESIGNATED_WAKER) != 0
        # no waiters, or there is a designated waker already (no need to wake
        # another one), try quick unlock
        _, success = @word.compare_and_set(word, word &- WLOCK, :release, :relaxed)
        return if success
      end

      # must try to wakeup a waiter
      unlock_slow
    end

    @[AlwaysInline]
    def runlock : Nil
      # uncontended
      word, success = @word.compare_and_set(RLOCK, UNLOCKED, :release, :relaxed)
      return if success

      # sanity check
      if (word & RMASK) == 0
        raise RuntimeError.new("Can't runlock Sync::MU that isn't held")
      end

      if (word & WAITING) == 0 || (word & DESIGNATED_WAKER) != 0 || (word & RMASK) > RLOCK
        # no waiters, there is a designated waker already (no need to wake
        # another one), or there are still readers, try quick unlock
        _, success = @word.compare_and_set(word, word &- RLOCK, :release, :relaxed)
        return if success
      end

      # must try to wakeup a waiter
      runlock_slow
    end

    @[NoInline]
    def unlock_slow : Nil
      unlock_slow_impl(sub_on_release: WLOCK)
    end

    @[NoInline]
    def runlock_slow : Nil
      unlock_slow_impl(sub_on_release: RLOCK)
    end

    private def unlock_slow_impl(sub_on_release) : Nil
      attempts = 0

      while true
        word = @word.get(:relaxed)

        if (word & WAITING) == 0 || (word & DESIGNATED_WAKER) != 0 || (word & RMASK) > RLOCK
          # no waiters, there is a designated waker (no need to wake another
          # one), or there are still readers, try release lock
          _, success = @word.compare_and_set(word, word - sub_on_release, :release, :relaxed)
          return if success
        elsif (word & SPINLOCK) == 0
          # there might be a waiter, and no designated waker, try to acquire
          # spinlock, and release the lock (early)
          _, success = @word.compare_and_set(word, (word | SPINLOCK | DESIGNATED_WAKER) &- sub_on_release, :acquire_release, :relaxed)
          if success
            # spinlock is held
            wake_waiters
            return
          end
        end

        attempts = Crystal::System::Thread.delay(attempts)
      end
    end

    # Resume a single writer or resume all readers.
    # The spinlock must have been acquired; it will be released before returning.
    protected def wake_waiters : Nil
      wake = Crystal::PointerLinkedList(Waiter).new
      writer_waiting = 0_u32

      if first_waiter = @waiters.shift?
        wake.push(first_waiter)

        if first_waiter.value.reader?
          @waiters.each do |waiter|
            if waiter.value.reader?
              @waiters.delete(waiter)
              wake.push(waiter)
            else
              # found a writer, prevent new readers from locking
              writer_waiting = WRITER_WAITING
            end
          end
        end
      end

      # update flags
      clear = 0_u32
      clear |= DESIGNATED_WAKER if wake.empty? # nothing to wake => no designated waker
      clear |= WAITING if @waiters.empty?      # no more waiters => nothing waiting

      release_spinlock(set: writer_waiting, clear: clear)

      wake.consume_each do |waiter|
        waiter.value.wake
      end
    end

    def held? : Bool
      word = @word.get(:relaxed)
      (word & WLOCK) != 0
    end

    def rheld? : Bool
      word = @word.get(:relaxed)
      (word & RMASK) != 0
    end

    private def acquire_spinlock
      attempts = 0

      while true
        word = @word.get(:relaxed)

        if (word & SPINLOCK) == 0
          _, success = @word.compare_and_set(word, word | SPINLOCK, :acquire, :relaxed)
          return if success
        end

        attempts = Crystal::System::Thread.delay(attempts)
      end
    end

    private def release_spinlock(set = 0_u32, clear = 0_u32)
      word = @word.get(:relaxed)

      while true
        word, success = @word.compare_and_set(word, (word | set) & ~(SPINLOCK | clear), :release, :relaxed)
        return if success
      end
    end

    protected def try_transfer(wake : Pointer(Crystal::PointerLinkedList(Waiter)), first_waiter : Pointer(Waiter), all_readers : Bool) : Nil
      first_is_writer = first_waiter.value.writer?

      next_waiter = first_waiter.value.next
      next_waiter = Pointer(Waiter).null if next_waiter == first_waiter

      zero_to_acquire = first_is_writer ? ANY_LOCK : WLOCK | WRITER_WAITING

      # there's no pointerof(self), so we make do:
      mu = first_waiter.value.cv_mu

      old_word = @word.get(:relaxed)
      first_cant_acquire = (old_word & zero_to_acquire) != 0

      # We will transfer elements of *wake* to @waiters if all of:
      # - some thread holds the lock, and
      # - the spinlock is not held, and
      # - mu cannot be acquired in the mode of the first waiter, or there's more
      #   than one thread on wake and not all are readers, and
      # - we acquire the spinlock on the first try.
      #
      # The requirement that some thread holds the lock ensures that at least
      # one of the transferred waiters will be woken.
      if ((old_word & ANY_LOCK) != 0 &&
         (old_word & SPINLOCK) == 0 &&
         (first_cant_acquire || (!next_waiter.null? && !all_readers)))
        # acquire the spinlock + mark mu as having waiters
        _, success = @word.compare_and_set(old_word, old_word | SPINLOCK | WAITING, :acquire, :relaxed)
        return unless success

        set_on_release = 0_u32
        transferred_a_writer = false
        woke_a_reader = false

        if first_cant_acquire
          transfer(first_waiter, from: wake)
          transferred_a_writer = first_is_writer
        else
          woke_a_reader = !first_is_writer
        end

        wake.value.each do |waiter|
          is_writer = waiter.value.writer?

          # we transfer this waiter if any of:
          # - the first waiter can't acquire mu,
          # - the first waiter is a writer, or
          # - this element is a writer
          if waiter.value.cv_mu != mu
            # edge case: waiter doesn't wait for this mu, wake it
          elsif first_cant_acquire || first_is_writer || is_writer
            transfer(waiter, from: wake)
            transferred_a_writer ||= is_writer
          else
            woke_a_reader ||= !is_writer
          end
        end

        # claim a waiting writer if we transferred one, except if we woke
        # readers, in which case we want those readers to be able to acquire
        # immediately
        if transferred_a_writer && !woke_a_reader
          set_on_release |= WRITER_WAITING
        end

        # release spinlock (WAITING has already been set on acquire)
        release_spinlock(set_on_release)
      end
    end

    private def transfer(waiter, from)
      from.value.delete(waiter)
      @waiters.push(waiter)

      # no need to set waiting (it's already true) but we must tell CV#wait
      # that the waiter has been transferred and is no longer a CV waiter
      waiter.value.cv_mu = Pointer(MU).null
    end

    # Returns true if *fiber* is currently in the waiters list.
    def waiting?(fiber : Fiber) : Bool
      found = false

      unless @waiters.empty?
        acquire_spinlock

        @waiters.each do |waiter|
          if waiter.value.@fiber == fiber
            found = true
            break
          end
        end

        release_spinlock
      end

      found
    end
  end
end
