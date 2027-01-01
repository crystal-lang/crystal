require "spec"
require "../../support/env"
require "../../support/tempfile"
require "compiler/crystal/codegen/cache_dir"

describe Crystal::CacheDir do
  it "does not create the cache directory when resolving it" do
    with_tempdir("cachedir-no-create", chdir: false) do |dir|
      cache_dir = File.join(dir, "cache")

      with_env({"CRYSTAL_CACHE_DIR" => cache_dir}) do
        Crystal::CacheDir.new.dir.should eq(File.expand_path(cache_dir))
        Dir.exists?(cache_dir).should be_false
      end
    end
  end

  it "locks multiple compilation directories" do
    with_tempdir("cachedir-multi-lock", chdir: false) do |dir|
      cache = Crystal::CacheDir.new(dir)
      counter = 0

      cache.lock("one_spec") do |cachedir|
        counter += 1
        Dir.exists?(cachedir).should be_true

        cache.lock("another_spec") do |otherdir|
          counter += 1
          Dir.exists?(otherdir).should be_true
        end
      end
      counter.should eq(2)
    end
  end

  it "locks a compilation directory recursively" do
    with_tempdir("cachedir-recursive-lock", chdir: false) do |dir|
      cache = Crystal::CacheDir.new(dir)
      counter = 0

      cache.lock("spec") do |cachedir|
        counter += 1

        acquired = cache.try_lock?("spec") do |nested_dir|
          counter += 1
          nested_dir.should eq(cachedir)
        end

        acquired.should be_true
      end
      counter.should eq(2)
    end
  end

  it "won't lock a compilation directory owned by another fiber" do
    with_tempdir("cachedir-lock-owner", chdir: false) do |dir|
      cache = Crystal::CacheDir.new(dir)

      cache.lock("spec") do |cachedir|
        other_fiber_acquired = Channel(Bool).new(2)
        spawn do
          other_fiber_acquired.send(cache.try_lock?("spec") { })
          other_fiber_acquired.send(cache.try_lock?("spec", shared: true) { })
        end
        other_fiber_acquired.receive.should be_false
        other_fiber_acquired.receive.should be_false
      end
    end
  end

  it "locks a shared directory from different fibers" do
    with_tempdir("cachedir-lock-owner", chdir: false) do |dir|
      cache = Crystal::CacheDir.new(dir)

      cache.lock("spec", shared: true) do |cachedir|
        other_fiber_acquired = Channel(Bool).new
        spawn do
          other_fiber_acquired.send(cache.try_lock?("spec", shared: true) { })
        end
        other_fiber_acquired.receive.should be_true
      end
    end
  end

  describe "cleanup" do
    it "deletes compilation directories but the N most recently accessed" do
      with_tempdir("cachedir-cleanup", chdir: false) do |dir|
        cache = Crystal::CacheDir.new(dir, rotate: 10)
        oldest = Time.unix(1)

        unused = cache.join("unused")
        Dir.mkdir(unused)
        File.utime(oldest, oldest, unused)

        10.times do |i|
          entry = cache.join("recent-#{i}")
          Dir.mkdir(entry)
          File.utime(oldest + 1.second, oldest + 1.second, entry)
        end

        cache.cleanup

        10.times { |i| Dir.exists?(cache.join("recent-#{i}")).should be_true }
        Dir.exists?(cache.join("unused")).should be_false
      end
    end

    it "keeps compilation directories modified within the keepalive period" do
      with_tempdir("cachedir-keepalive", chdir: false) do |dir|
        cache = Crystal::CacheDir.new(dir, rotate: 0, keepalive: 5.days)
        recent_time = 1.day.ago
        expired_time = 20.days.ago

        recent = cache.join("recent")
        Dir.mkdir(recent)
        File.utime(recent_time, recent_time, recent)

        expired = cache.join("expired")
        Dir.mkdir(expired)
        File.utime(expired_time, expired_time, expired)

        cache.cleanup

        Dir.exists?(recent).should be_true
        Dir.exists?(expired).should be_false
      end
    end

    it "skips locked compilation directories" do
      with_tempdir("lock-aware-cachedir-cleanup", chdir: false) do |dir|
        cache = Crystal::CacheDir.new(dir, rotate: 5)
        oldest = Time.unix(1)

        unused = cache.join("unused")
        Dir.mkdir(unused)
        File.utime(oldest, oldest, unused)

        5.times do |i|
          entry = cache.join("recent-#{i}")
          Dir.mkdir(entry)
          File.utime(oldest + 1.second, oldest + 1.second, entry)
        end

        cache.lock("compiler") do |compiler|
          File.utime(oldest, oldest, compiler)

          cache.lock("macro", shared: true) do |shared|
            File.utime(oldest, oldest, shared)
            cache.cleanup
          end
        end

        5.times { |i| Dir.exists?(cache.join("recent-#{i}")).should be_true }
        Dir.exists?(cache.join("compiler")).should be_true
        Dir.exists?(cache.join("macro")).should be_true
        Dir.exists?(cache.join("unused")).should be_false
      end
    end
  end

  describe "settings" do
    it "rotate" do
      with_env({"CRYSTAL_CACHE_ROTATE" => nil}) do
        Crystal::CacheDir.default_rotate.should eq(10)
      end
      with_env({"CRYSTAL_CACHE_ROTATE" => "100"}) do
        Crystal::CacheDir.default_rotate.should eq(100)
      end
      with_env({"CRYSTAL_CACHE_ROTATE" => "abc"}) do
        expect_raises(Crystal::Error) { Crystal::CacheDir.default_rotate }
      end
    end

    it "keepalive" do
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => nil}) do
        Crystal::CacheDir.default_keepalive.should eq(1.hour)
      end
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => "15s"}) do
        Crystal::CacheDir.default_keepalive.should eq(15.seconds)
      end
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => "100m"}) do
        Crystal::CacheDir.default_keepalive.should eq(100.minutes)
      end
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => "5h"}) do
        Crystal::CacheDir.default_keepalive.should eq(5.hours)
      end
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => "1d"}) do
        Crystal::CacheDir.default_keepalive.should eq(1.day)
      end
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => "3w"}) do
        Crystal::CacheDir.default_keepalive.should eq(3.weeks)
      end
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => "10"}) do
        expect_raises(Crystal::Error) { Crystal::CacheDir.default_keepalive }
      end
      with_env({"CRYSTAL_CACHE_KEEPALIVE" => "bm"}) do
        expect_raises(Crystal::Error) { Crystal::CacheDir.default_keepalive }
      end
    end
  end
end
