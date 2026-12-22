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
    crystal("env", "CRYSTAL_PATH", env: {"CRYSTAL_PATH" => "crystal-path"})
      .should(be_success)
      .output.should(eq "crystal-path\n")
  end

  it "prints multiple vars" do
    crystal("env", "CRYSTAL_VERSION", "CRYSTAL_PATH", env: {"CRYSTAL_PATH" => "crystal-path"})
      .should(be_success)
      .output.should(match(/^\d+\.\d+\.\d+(-dev)?\ncrystal-path\n$/))
  end
end
