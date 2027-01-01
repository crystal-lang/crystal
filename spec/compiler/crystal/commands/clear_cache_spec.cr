require "../../../spec_helper"

describe Crystal::Command do
  describe "clear_cache" do
    around_each do |example|
      old_cache_dir = CacheDir.instance
      with_tempdir("clear_cache", chdir: false) do |cache_dir|
        CacheDir.instance = CacheDir.new(cache_dir)
        example.run
      ensure
        CacheDir.instance = old_cache_dir
      end
    end

    it "clears any cached compiler files" do
      file_path = File.tempname(dir: CacheDir.instance.dir)
      Dir.mkdir_p(File.dirname(file_path))
      File.touch(file_path)
      File.exists?(file_path).should be_true

      Crystal::Command.run(["clear_cache"])

      File.exists?(file_path).should be_false
      File.exists?(CacheDir.instance.dir).should be_false
    end
  end
end
