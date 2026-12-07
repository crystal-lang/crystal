require "./spec_helper"

describe "`crystal env`" do
  it "prints all env vars" do
    crystal("env")
      .should(be_success)
      .output
      .should(contain "CRYSTAL_PATH=")
      .should(contain "CRYSTAL_LIBRARY_PATH=")
      .should(contain "CRYSTAL_CACHE_DIR=")
      .should(contain "CRYSTAL_VERSION=")
  end

  it "prints var" do
    crystal("env", "CRYSTAL_VERSION")
      .should(be_success)
      .output.should(match(/^\d+\.\d+\.\d+(-dev)?$/))
  end

  it "prints var from ENV" do
    with_tempfile("cache-dir") do |cache_dir|
      crystal("env", "CRYSTAL_CACHE_DIR", env: {"CRYSTAL_CACHE_DIR" => cache_dir})
        .should(be_success)
        .output.should(eq("#{File.expand_path(cache_dir)}\n"))
    end
  end

  it "prints multiple vars" do
    crystal("env", "CRYSTAL_VERSION", "CRYSTAL_PATH")
      .should(be_success)
      .output.should(match(/^\d+\.\d+\.\d+(-dev)?\n(\.\/|\.\\)?lib[:;].*$/))
  end
end
