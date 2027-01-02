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

  it "uses the given prelude" do
    prelude = "./#{Path[fixture_path("custom-prelude.cr")].relative_to(Dir.current).to_posix}"
    crystal("spec", "--prelude", prelude, fixture_path("hello-world_spec.cr"))
      .should(be_success)
      .output.should(contain("custom prelude\n"))
  end

  it "uses the prelude from CRYSTAL_OPTS" do
    prelude = "./#{Path[fixture_path("custom-prelude.cr")].relative_to(Dir.current).to_posix}"
    crystal("spec", fixture_path("hello-world_spec.cr"), env: {"CRYSTAL_OPTS" => "--prelude=#{Process.quote(prelude)}"})
      .should(be_success)
      .output.should(contain("custom prelude\n"))
  end
end
