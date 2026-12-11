require "../error"

module Crystal
  # Manages cache files in the ".crystal" directory.
  #
  # For each compiled program a directory is created in the cache
  # that stores .bc and .o files that could possibly be reused
  # from a previous compilation.
  #
  # To keep the cache dir small, only the N most recently used
  # directories are kept. We use the directory's modification
  # time for this.
  class CacheDir
    private COMPILER_LOCK_FILENAME = "compiler.lock"
    private CACHE_LOCK_FILENAME    = "cache.lock"

    # How many cache-dirs to keep before deleting the oldest ones.
    def self.default_rotate
      string = ENV.fetch("CRYSTAL_CACHE_ROTATE", "10")
      string.to_i?(whitespace: false) || raise Error.new("Invalid value #{string} for CRYSTAL_CACHE_ROTATE")
    end

    # How long to keep cache-dirs before deleting the oldest ones, with time suffix.
    def self.default_keepalive
      string = default_keepalive_string
      if value = string[0...-1].to_i?(whitespace: false)
        case string[-1]
        when 'w' then return value.weeks
        when 'd' then return value.days
        when 'm' then return value.minutes
        when 'h' then return value.hours
        when 's' then return value.seconds
        end
      end
      raise Error.new("Invalid value #{string} for CRYSTAL_CACHE_KEEPALIVE")
    end

    def self.default_keepalive_string
      ENV.fetch("CRYSTAL_CACHE_KEEPALIVE", "1h")
    end

    def self.instance
      @@instance ||= new
    end

    class_setter instance : CacheDir?

    # Returns the cache directory.
    getter(dir : String) { CacheDir.search_cache_directory }

    # Protected by the global cache-lock.
    @owners = {} of String => Fiber

    def initialize(@dir = nil, *, @rotate : Int32 = CacheDir.default_rotate, @keepalive : Time::Span = CacheDir.default_keepalive)
    end

    # Yields the directory where cache files related to the main *filename* will
    # be stored.
    # The directory will be created if it doesn't exist.
    # The directory is owned by the current fiber for the duration of the block.
    def lock(filename : String, *, shared = false, &) : Nil
      loop do
        try_lock?(filename, shared: shared) { |dir| return yield dir }
        sleep 100.milliseconds
      end
    end

    # Identical to `#lock` but returns false without yielding if the lock can't
    # be immediately acquired.
    def try_lock?(filename : String, *, shared = false, &) : Bool
      cachedir = directory_path(filename)
      file = nil

      begin
        Dir.mkdir_p(dir)
        synchronize do
          if owner = @owners[cachedir]?
            return false unless owner.same?(Fiber.current)

            # This process already holds the lock, we can borrow it from the outer-scope. No need to open + flock.
          else
            Dir.mkdir_p(cachedir)

            file = try_lock_impl?(cachedir, shared: shared)
            return false unless file

            unless shared
              # Remember the fiber that owns the lock for reentrancy.
              @owners[cachedir] = Fiber.current
            end
          end

          File.touch(cachedir)
        end

        yield cachedir
        true
      ensure
        if file
          if shared
            file.close
          else
            # Reentrant calls borrow the outer scope's handle (file is nil).
            # Only the outer scope opens the file and releases the flock.
            synchronize do
              @owners.delete(cachedir)
              file.close
            end
          end
        end
      end
    end

    private def try_lock_impl?(cachedir, *, shared = false)
      file = File.open(File.join(cachedir, COMPILER_LOCK_FILENAME), "a+")
      begin
        if shared
          file.flock_shared(blocking: false)
        else
          file.flock_exclusive(blocking: false)
        end
      rescue ex
        file.close
        if ex.is_a?(IO::Error)
          # TODO: we shouldn't have to check the system error to distinguish
          # "failed to acquire the lock" from other possible errors, or even
          # need an exception to be raised.
          {% if flag?(:win32) %}
            return if ex.os_error == WinError::ERROR_LOCK_VIOLATION
          {% else %}
            return if ex.os_error.in?(Errno::EWOULDBLOCK, Errno::EAGAIN)
          {% end %}
        end
        raise ex
      end
      file
    end

    private def directory_path(filename : String)
      filename = ::Path[filename]

      name = String.build do |io|
        filename.each_part do |part|
          if io.empty?
            if part == "#{filename.anchor}"
              part = "#{filename.drive}"[..0]
            end
          else
            io << '-'
          end
          io << part
        end
      end

      join(name)
    end

    # Keeps the recent and N most recent entries (keepalive, rotate), skips
    # older entries still in use, and removes all others.
    def cleanup : Nil
      return unless Dir.exists?(dir)

      synchronize do
        cachedirs = [] of {String, Float64}
        keepalive = Time.utc - @keepalive

        Dir.each_child(dir) do |name|
          cachedir = join(name)

          next unless info = File.info?(cachedir)
          next unless info.directory?
          next unless info.modification_time < keepalive

          cachedirs << {cachedir, info.modification_time.to_unix_f}
        end

        cachedirs
          .sort_by! { |(_, mtime)| -mtime }
          .skip(@rotate)
          .each { |(cachedir, _)| cleanup(cachedir) }
      end
    end

    private def cleanup(cachedir)
      FileUtils.rm_rf(cachedir) if idle?(cachedir)
    rescue File::Error
    end

    private def idle?(cachedir)
      return false if @owners.has_key?(cachedir)
      return false unless file = try_lock_impl?(cachedir)

      file.close
      true
    end

    # Locks the global cache lock for the duration of the block.
    private def synchronize(&)
      File.open(join(CACHE_LOCK_FILENAME), "a+") do |file|
        file.flock_exclusive { yield }
      end
    end

    # Returns a filename that has prepended the cache directory.
    def join(filename)
      File.join(dir, filename)
    end

    def self.search_cache_directory
      # Try to use one of these as a cache directory, in order
      candidates = {% begin %}
        [
          ENV["CRYSTAL_CACHE_DIR"]?,
          {% if flag?(:windows) %}
            ENV["LOCALAPPDATA"]?.try { |dir| "#{dir}/crystal/cache" },
            ENV["USERPROFILE"]?.try { |home| "#{home}/.cache/crystal" },
            ENV["USERPROFILE"]?.try { |home| "#{home}/.crystal" },
          {% else %}
            ENV["XDG_CACHE_HOME"]?.try { |home| "#{home}/crystal" },
            ENV["HOME"]?.try { |home| "#{home}/.cache/crystal" },
            ENV["HOME"]?.try { |home| "#{home}/.crystal" },
          {% end %}
          ".crystal",
        ]
      {% end %}
      candidates = candidates
        .compact
        .map! { |file| File.expand_path(file) }
        .uniq!

      # Return the first usable one. The directory is only created when it
      # is actually used (see `#try_lock?`), so merely resolving the path does
      # not mutate the file system.
      candidates.each do |candidate|
        return candidate if usable_cache_directory?(candidate)
      end

      msg = String.build do |io|
        io.puts "Error: can't create cache directory."
        io.puts
        io.puts "Crystal needs a cache directory. These directories were candidates for it:"
        io.puts
        candidates.each do |candidate|
          io << " - " << candidate << '\n'
        end
        io.puts
        io.puts "but none of them are writable."
        io.puts
        io.puts "Please specify a writable cache directory by setting the CRYSTAL_CACHE_DIR environment variable."
      end

      puts msg
      exit 1
    end

    # Returns whether the directory at *path* is usable as cache directory:
    # it either already exists as a directory, or it can be created, which
    # requires the closest existing ancestor to be a writable directory.
    private def self.usable_cache_directory?(path : String) : Bool
      current = path
      until Dir.exists?(current)
        return false if File.exists?(current) || File.symlink?(current)
        parent = File.dirname(current)
        return false if parent == current
        current = parent
      end
      current == path || File::Info.writable?(current)
    end
  end
end
