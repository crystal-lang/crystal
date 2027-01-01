require "spec"
require "./spec_helper"

describe "`crystal spec`" do
  it "shows usage with --help" do
    crystal("spec", "--help")
      .should(be_success)
      .output.should(contain("Usage: crystal spec"))
  end

  it "runs a spec file" do
    crystal("spec", fixture_path("hello-world_spec.cr"))
      .should(be_success)
  end

  it "runs a spec file given after a runner option" do
    crystal("spec", "-v", fixture_path("hello-world_spec.cr"))
      .should(be_success)
      .output.should(contain("succeeds"))
  end

  it "forwards arguments after -- unchanged to the spec runner" do
    with_tempdir "spec-double-dash" do
      Dir.mkdir("spec")
      Dir.mkdir("extra")
      File.write("spec/argv_spec.cr", %(puts ARGV.join(" ")\n))

      crystal("spec", "--", "-p", "extra", "nonexistent.cr")
        .should(be_success)
        .output.should(contain("-p extra nonexistent.cr"))
    end
  end

  it "errors when a given directory contains no spec files" do
    with_tempdir "spec-empty-dir" do
      Dir.mkdir("empty")

      crystal("spec", "empty")
        .should(be_failure(1))
        .error.should(contain("'empty' contains no spec files"))
    end
  end

  it "keeps bundled runner option values when a matching directory exists" do
    with_tempdir "spec-bundled-option-value" do
      Dir.mkdir("spec")
      Dir.mkdir("passes")
      File.write("spec/sample_spec.cr", %(require "spec"\nit("passes") { 1.should eq(1) }\nit("other") { 1.should eq(2) }\n))

      crystal("spec", "-pe", "passes")
        .should(be_success)
        .output.should(contain("1 examples, 0 failures"))
    end
  end

  it "forwards --location=FILE:LINE to the spec runner" do
    with_tempdir "spec-location-option" do
      Dir.mkdir("spec")
      File.write("spec/sample_spec.cr", %(require "spec"\nit("first") { 1.should eq(1) }\nit("second") { 1.should eq(2) }\n))

      crystal("spec", "--location=spec/sample_spec.cr:2")
        .should(be_success)
        .output.should(contain("1 examples, 0 failures"))
    end
  end

  {% unless flag?(:win32) %}
    it "errors when a given directory cannot be read" do
      pending! "Spec cannot run as superuser" if LibC.getuid == 0

      with_tempdir "spec-unreadable-dir" do
        {0o111, 0o444}.each do |mode|
          Dir.mkdir("locked")
          File.write("locked/sample_spec.cr", "")
          File.chmod("locked", mode)

          crystal("spec", "locked")
            .should(be_failure(1))
            .error.should(match(/Error: .*directory: .locked.: Permission denied\n\z/))
        ensure
          File.chmod("locked", 0o755)
          FileUtils.rm_r("locked")
        end
      end
    end
  {% end %}

  it "treats a directory name with glob characters literally" do
    with_tempdir "spec-glob-dir" do
      Dir.mkdir(".a")
      File.write(".a/other_spec.cr", %(require "spec"\nit("wrong") { 1.should eq(2) }\n))
      Dir.mkdir(".[a]")
      File.write(".[a]/sample_spec.cr", %(require "spec"\nit("ok") { 1.should eq(1) }\n))

      crystal("spec", ".[a]")
        .should(be_success)
        .output.should(contain("1 examples, 0 failures"))
    end
  end
end
