# :nodoc:
class Crystal::EventLoop::Wasi < Crystal::EventLoop
  def self.default_file_blocking?
    true
  end

  def self.default_socket_blocking?
    false
  end

  def initialize(parallelism : Int32)
  end

  def close : Nil
  end

  # Runs the event loop.
  def run(blocking : Bool) : Bool
    raise NotImplementedError.new("Crystal::Wasi::EventLoop.run")
  end

  def interrupt : Nil
    raise NotImplementedError.new("Crystal::Wasi::EventLoop.interrupt")
  end

  def sleep(duration : ::Time::Span) : Nil
    # block the single thread until we support fiber swapcontext
    System::Thread.sleep(duration)
  end

  def timeout(deadline : Time::Instant, token : Fiber::CancelationToken) : Bool
    raise NotImplementedError.new("Crystal::Wasi::EventLoop#timeout")
  end

  # Creates a timeout_event.
  def create_timeout_event(fiber) : Crystal::EventLoop::Event
    raise NotImplementedError.new("Crystal::Wasi::EventLoop.create_timeout_event")
  end

  def pipe(read_blocking : Bool?, write_blocking : Bool?) : {IO::FileDescriptor, IO::FileDescriptor}
    {% if flag?(:wasip1) || flag?(:wasip2) %}
      raise NotImplementedError.new("Crystal::EventLoop::Wasi#pipe")
    {% else %}
      r, w = System::FileDescriptor.system_pipe
      # Default to blocking until the event loop supports waiting for pipe I/O.
      System::FileDescriptor.set_blocking(r, false) if read_blocking == false
      System::FileDescriptor.set_blocking(w, false) if write_blocking == false
      {
        IO::FileDescriptor.new(handle: r),
        IO::FileDescriptor.new(handle: w),
      }
    {% end %}
  end

  def open(path : String, flags : Int32, permissions : File::Permissions, blocking : Bool?) : {System::FileDescriptor::Handle, Bool} | Errno | WinError
    fd = LibC.open(path.check_no_null_byte, flags, permissions)
    return Errno.value if fd == -1

    # WASI filesystem descriptors are always blocking
    {fd, true}
  end

  # TODO: LibWasi.fd_read
  def read(file_descriptor : Crystal::System::FileDescriptor, slice : Bytes) : Int32
    evented_read(file_descriptor, "Error reading file_descriptor") do
      LibC.read(file_descriptor.fd, slice, slice.size).tap do |return_code|
        if return_code == -1 && Errno.value == Errno::EBADF
          raise IO::Error.new "File not open for reading", target: file_descriptor
        end
      end
    end
  end

  def pread(file_descriptor : System::FileDescriptor, slice : Bytes, offset : Int64) : Int32
    evented_read(file_descriptor, "Error reading file_descriptor") do
      LibC.pread(file_descriptor.fd, slice, slice.size, offset)
    end
  end

  def wait_readable(file_descriptor : Crystal::System::FileDescriptor) : Nil
    evented_wait_readable(file_descriptor) do
      raise IO::TimeoutError.new("Read timed out")
    end
  end

  # TODO: LibWasi.fd_write
  def write(file_descriptor : Crystal::System::FileDescriptor, slice : Bytes) : Int32
    evented_write(file_descriptor, "Error writing file_descriptor") do
      LibC.write(file_descriptor.fd, slice, slice.size).tap do |return_code|
        {% if flag?(:wasip2) %}
          # wasi-libc preview 2 reports EIO for writes to read-only files.
          if return_code == -1 && Errno.value == Errno::EIO
            flags = LibC.fcntl(file_descriptor.fd, LibC::F_GETFL)
            if flags != -1 && (flags & LibC::O_RDWR) == LibC::O_RDONLY
              raise IO::Error.new "File not open for writing", target: file_descriptor
            end
            Errno.value = Errno::EIO
          end
        {% end %}
        if return_code == -1 && Errno.value == Errno::EBADF
          raise IO::Error.new "File not open for writing", target: file_descriptor
        end
      end
    end
  end

  def wait_writable(file_descriptor : Crystal::System::FileDescriptor) : Nil
    evented_wait_writable(file_descriptor) do
      raise IO::TimeoutError.new("Write timed out")
    end
  end

  def reopened(file_descriptor : Crystal::System::FileDescriptor) : Nil
    # No events to update until the event loop supports waiting for file I/O.
  end

  # TODO: LibWasi.sock_shutdown
  def shutdown(file_descriptor : Crystal::System::FileDescriptor) : Nil
    evented_close(file_descriptor)
  end

  def close(file_descriptor : Crystal::System::FileDescriptor) : Nil
    file_descriptor.file_descriptor_close
  end

  def socket(family : ::Socket::Family, type : ::Socket::Type, protocol : ::Socket::Protocol, blocking : Bool | ::Nil) : {::Socket::Handle, Bool}
    raise NotImplementedError.new("Crystal::EventLoop::Wasi#socket")
  end

  def socketpair(type : ::Socket::Type, protocol : ::Socket::Protocol) : Tuple({::Socket::Handle, ::Socket::Handle}, Bool)
    raise NotImplementedError.new("Crystal::EventLoop::Wasi#socketpair")
  end

  # TODO: LibWasi.sock_recv
  def read(socket : ::Socket, slice : Bytes) : Int32
    evented_read(socket, "Error reading socket") do
      LibC.recv(socket.fd, slice, slice.size, 0).to_i32
    end
  end

  def wait_readable(socket : ::Socket) : Nil
    evented_wait_readable(socket) do
      raise IO::TimeoutError.new("Read timed out")
    end
  end

  # TODO: LibWasi.sock_send
  def write(socket : ::Socket, slice : Bytes) : Int32
    evented_write(socket, "Error writing to socket") do
      LibC.send(socket.fd, slice, slice.size, 0)
    end
  end

  def wait_writable(socket : ::Socket) : Nil
    evented_wait_writable(socket) do
      raise IO::TimeoutError.new("Write timed out")
    end
  end

  def receive_from(socket : ::Socket, slice : Bytes) : Tuple(Int32, ::Socket::Address)
    raise NotImplementedError.new "Crystal::Wasi::EventLoop#receive_from"
  end

  def send_to(socket : ::Socket, slice : Bytes, address : ::Socket::Address) : Int32
    raise NotImplementedError.new "Crystal::Wasi::EventLoop#send_to"
  end

  def connect(socket : ::Socket, address : ::Socket::Addrinfo | ::Socket::Address, timeout : ::Time::Span | ::Nil) : IO::Error?
    raise NotImplementedError.new "Crystal::Wasi::EventLoop#connect"
  end

  # TODO: LibWasi.sock_accept
  def accept(socket : ::Socket) : {::Socket::Handle, Bool}?
    raise NotImplementedError.new "Crystal::Wasi::EventLoop#accept"
  end

  def sendfile(socket : ::Socket, fd : System::FileDescriptor::Handle, offset : Int64, count : Int64, flags : Int32) : Int64 | Errno | WinError
    raise NotImplementedError.new "Crystal::Wasi::EventLoop#sendfile"
  end

  def shutdown(socket : ::Socket) : Nil
    evented_close(socket)
  end

  def close(socket : ::Socket) : Nil
    socket.socket_close
  end

  def evented_read(target, errno_msg : String, &) : Int32
    loop do
      bytes_read = yield
      if bytes_read != -1
        # `to_i32` is acceptable because `Slice#size` is an Int32
        return bytes_read.to_i32
      end

      if Errno.value == Errno::EAGAIN
        evented_wait_readable(target) do
          raise IO::TimeoutError.new("Read timed out")
        end
      else
        raise IO::Error.from_errno(errno_msg, target: target)
      end
    end
  end

  def evented_write(target, errno_msg : String, &) : Int32
    loop do
      bytes_written = yield
      if bytes_written != -1
        return bytes_written.to_i32
      end

      if Errno.value == Errno::EAGAIN
        evented_wait_writable(target) do
          raise IO::TimeoutError.new("Write timed out")
        end
      else
        raise IO::Error.from_errno(errno_msg, target: target)
      end
    end
  end

  # TODO: LibWasi.poll_oneoff
  private def evented_wait_readable(io, &)
    raise NotImplementedError.new("Crystal::EventLoop::Wasi#evented_wait_readable")
  end

  # TODO: LibWasi.poll_oneoff
  private def evented_wait_writable(io, &)
    raise NotImplementedError.new("Crystal::EventLoop::Wasi#evented_wait_writable")
  end

  private def evented_close(io)
    # nothing to do (yet)
  end
end

struct Crystal::EventLoop::Wasi::Event
  include Crystal::EventLoop::Event

  def add(timeout : Time::Span, timeout_select_action : Channel::TimeoutAction? = nil) : Nil
  end

  def add(timeout : Nil) : Nil
  end

  def free : Nil
  end

  def delete
  end
end
