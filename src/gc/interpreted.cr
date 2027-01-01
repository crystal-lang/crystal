# The interpreter allocates and collects memory for the VM.

module GC
  @[Primitive(:interpreter_gc_malloc)]
  def self.malloc(size : LibC::SizeT) : Void*
  end

  @[Primitive(:interpreter_gc_malloc_atomic)]
  def self.malloc_atomic(size : LibC::SizeT) : Void*
  end

  @[Primitive(:interpreter_gc_realloc)]
  def self.realloc(pointer : Void*, size : LibC::SizeT) : Void*
  end

  @[Primitive(:interpreter_gc_free)]
  def self.free(pointer : Void*) : Nil
  end

  @[Primitive(:interpreter_gc_collect)]
  def self.collect : Nil
  end

  @[Primitive(:interpreter_gc_try_enable)]
  private def self.try_enable : Bool
  end

  @[Primitive(:interpreter_gc_disable)]
  def self.disable : Nil
  end

  @[Primitive(:interpreter_gc_try_set_max_heap_size)]
  private def self.try_set_max_heap_size(size : UInt64) : Bool
  end

  @[Primitive(:interpreter_gc_is_heap_ptr)]
  def self.is_heap_ptr(pointer : Void*) : Bool
  end

  @[Primitive(:interpreter_gc_register_disappearing_link)]
  def self.register_disappearing_link(pointer : Void**) : Nil
  end

  @[Primitive(:interpreter_gc_stats)]
  def self.stats : Stats
  end

  @[Primitive(:interpreter_gc_prof_stats)]
  def self.prof_stats : ProfStats
  end

  @[Primitive(:interpreter_gc_register_finalizer)]
  private def self.register_finalizer(object : Void*, callback : Void* ->) : Nil
  end

  @[Primitive(:interpreter_gc_stop_world)]
  def self.stop_world : Nil
  end

  @[Primitive(:interpreter_gc_start_world)]
  def self.start_world : Nil
  end

  def self.enable : Nil
    raise "GC is not disabled" unless try_enable
  end

  def self.max_heap_size=(size : UInt64) : UInt64
    raise ArgumentError.new("max_heap_size must be 0") unless try_set_max_heap_size(size)
    size
  end

  def self.add_finalizer(object : Reference) : Nil
    add_finalizer_impl(object)
  end

  def self.add_finalizer(object) : Nil
  end

  private def self.add_finalizer_impl(object : T) : Nil forall T
    register_finalizer(object.as(Void*), ->(pointer : Void*) { pointer.as(T).finalize; nil })
  end

  def self.add_root(object : Reference)
    roots = @@roots ||= [] of Void*
    roots << object.as(Void*)
  end

  def self.current_thread_stack_bottom : {Void*, Void*}
    {Pointer(Void).null, Pointer(Void).null}
  end

  def self.lock_read : Nil
  end

  def self.unlock_read : Nil
  end

  def self.syscall(*args : *T, &proc : *T ->) : Nil forall T
    proc.call(*args)
  end
end
