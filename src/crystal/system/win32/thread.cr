require "c/processthreadsapi"
require "c/synchapi"
require "../panic"

module Crystal::System::Thread
  alias Handle = LibC::HANDLE

  @semaphore : LibC::HANDLE = LibC::HANDLE.new(-1.to_u64!) # LibC::INVALID_HANDLE_VALUE

  def to_unsafe
    @system_handle
  end

  private def init_handle
    @system_handle = GC.beginthreadex(
      security: Pointer(Void).null,
      stack_size: LibC::UInt.zero,
      start_address: ->Thread.thread_proc(Void*),
      arglist: self.as(Void*),
      initflag: LibC::UInt.zero,
      thrdaddr: Pointer(LibC::UInt).null,
    )
  end

  def self.init : Nil
    {% if flag?(:gnu) %}
      current_key = LibC.TlsAlloc
      if current_key == LibC::TLS_OUT_OF_INDEXES
        Crystal::System.panic("TlsAlloc()", WinError.value)
      end
      @@current_key = current_key
    {% end %}
  end

  def self.thread_proc(data : Void*) : LibC::UInt
    # ensure that even in the case of stack overflow there is enough reserved
    # stack space for recovery (for the main thread this is done in
    # `Exception::CallStack.setup_crash_handler`)
    stack_size = Crystal::System::Fiber::RESERVED_STACK_SIZE
    LibC.SetThreadStackGuarantee(pointerof(stack_size))

    data.as(::Thread).start
    LibC::UInt.zero
  end

  def self.current_handle : Handle
    # `GetCurrentThread` returns a _constant_ and is only meaningful as an
    # argument to Win32 APIs; to uniquely identify it we must duplicate the handle
    cur_proc = LibC.GetCurrentProcess
    if LibC.DuplicateHandle(cur_proc, LibC.GetCurrentThread, cur_proc, out handle, 0, true, LibC::DUPLICATE_SAME_ACCESS) == 0
      raise RuntimeError.from_winerror("DuplicateHandle")
    end
    handle
  end

  def self.yield_current : Nil
    LibC.SwitchToThread
  end

  # MinGW does not support TLS correctly
  {% if flag?(:gnu) %}
    @@current_key = uninitialized LibC::DWORD

    def self.current_thread : ::Thread
      th = current_thread?
      return th if th

      # Thread#start sets `Thread.current` as soon it starts. Thus we know
      # that if `Thread.current` is not set then we are in the main thread
      self.current_thread = ::Thread.new
    end

    def self.current_thread? : ::Thread?
      ptr = LibC.TlsGetValue(@@current_key)
      err = WinError.value
      unless err == WinError::ERROR_SUCCESS
        Crystal::System.panic("TlsGetValue()", err)
      end

      ptr.as(::Thread?)
    end

    def self.current_thread=(thread : ::Thread)
      if LibC.TlsSetValue(@@current_key, thread.as(Void*)) == 0
        Crystal::System.panic("TlsSetValue()", WinError.value)
      end
      thread
    end
  {% else %}
    @[ThreadLocal]
    @@current_thread : ::Thread?

    def self.current_thread : ::Thread
      @@current_thread ||= ::Thread.new
    end

    def self.current_thread? : ::Thread?
      @@current_thread
    end

    def self.current_thread=(@@current_thread : ::Thread)
    end
  {% end %}

  def self.sleep(time : ::Time::Span) : Nil
    # *time* must be finite, so it cannot be `LibC::INFINITE`, which is also
    # equal to `LibC::DWORD::MAX` (about 49.71 days)
    milliseconds = time.to_milliseconds.clamp(1_u32..LibC::INFINITE - 1).to_u32!

    GC.syscall(milliseconds) do |milliseconds_|
      LibC.Sleep(milliseconds_)
    end
  end

  private def system_join : Exception?
    if LibC.WaitForSingleObject(@system_handle, LibC::INFINITE) != LibC::WAIT_OBJECT_0
      return RuntimeError.from_winerror("WaitForSingleObject")
    end
    if LibC.CloseHandle(@system_handle) == 0
      return RuntimeError.from_winerror("CloseHandle")
    end
  end

  private def system_close
    LibC.CloseHandle(@system_handle)
  end

  private def close_semaphore
    LibC.CloseHandle(@semaphore) unless @semaphore == LibC::HANDLE.new(-1.to_u64!) # LibC::INVALID_HANDLE_VALUE
  end

  private def stack_address : Void*
    {% if LibC.has_method?("GetCurrentThreadStackLimits") %}
      LibC.GetCurrentThreadStackLimits(out low_limit, out high_limit)
      Pointer(Void).new(low_limit)
    {% else %}
      tib = LibC.NtCurrentTeb
      high_limit = tib.value.stackBase
      if LibC.VirtualQuery(tib.value.stackLimit, out mbi, sizeof(LibC::MEMORY_BASIC_INFORMATION)) == 0
        raise RuntimeError.from_winerror("VirtualQuery")
      end
      low_limit = mbi.allocationBase
      low_limit
    {% end %}
  end

  private def system_name=(name : String) : String
    {% if LibC.has_method?(:SetThreadDescription) %}
      LibC.SetThreadDescription(@system_handle, System.to_wstr(name))
    {% end %}
    name
  end

  def self.init_suspend_resume : Nil
  end

  private def system_suspend : Nil
    if LibC.SuspendThread(@system_handle) == -1
      Crystal::System.panic("SuspendThread()", WinError.value)
    end
  end

  private def system_wait_suspended : Nil
    # context must be aligned on 16 bytes but we lack a mean to force the
    # alignment on the struct, so we overallocate then realign the pointer:
    local = uninitialized UInt8[sizeof(Tuple(LibC::CONTEXT, UInt8[15]))]
    thread_context = local.to_unsafe.align_up(16).as(LibC::CONTEXT*)
    thread_context.value.contextFlags = LibC::CONTEXT_FULL

    if LibC.GetThreadContext(@system_handle, thread_context) == -1
      Crystal::System.panic("GetThreadContext()", WinError.value)
    end
  end

  private def system_resume : Nil
    if LibC.ResumeThread(@system_handle) == -1
      Crystal::System.panic("ResumeThread()", WinError.value)
    end
  end

  protected def init_semaphore : Nil
    @semaphore = LibC.CreateSemaphoreA(nil, 0, LibC::LONG::MAX, nil)

    if @semaphore == LibC::HANDLE.new(-1.to_u64!) # LibC::INVALID_HANDLE_VALUE
      raise RuntimeError.from_winerror("CreateSemaphoreA")
    end
  end

  def wait : Nil
    unless LibC.WaitForSingleObject(@semaphore, LibC::INFINITE) == LibC::WAIT_OBJECT_0
      raise RuntimeError.from_winerror("WaitForSingleObject")
    end
  end

  def wake : Nil
    if LibC.ReleaseSemaphore(@semaphore, 1, out _) == 0
      raise RuntimeError.from_winerror("ReleaseSemaphore")
    end
  end
end
