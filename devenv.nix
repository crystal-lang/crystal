{ pkgs, lib, config, inputs, ... }:

{
  dotenv.enable = true;

  packages = [
    pkgs.ameba
  ];

  scripts = {
    "asciidoc-linter".exec = "${pkgs.uv}/bin/uv tool run --from git+https://github.com/docToolchain/asciidoc-linter/@52e7fa5982d980eefd5b548f68ff6f58767fe772 asciidoc-linter $@";
  };

  git-hooks.hooks = {
    # keep-sorted start block=yes
    ameba = {
      enable = true;
      name = "Ameba";
      entry = "${pkgs.ameba}/bin/ameba --fix";
      files = "\\.cr$";
      excludes = ["^lib/"];
      pass_filenames = true;
    };
    asciidoc-linter = {
      enable = true;
      name = "Asciidoc Linter";
      entry = "asciidoc-linter --format plain";
      files = "\\.adoc$";
      #pass_filenames = true;
    };
    check-toml.enable = true;
    check-vcs-permalinks.enable = true;
    circleci.enable = true;
    crystal.enable = true;
    keep-sorted.enable = true;
    makefile_both = {
      enable = true;
      name = "Change both Makefile and Makefile.win";
      entry = ''${pkgs.runtimeShell} -c 'test "$#" -ne 1 || (echo "Changes only in $@" && false)' --'';
      files = "^Makefile(\.win)?$";
      pass_filenames = true;
    };
    mbake = {
      enable = true;
      name = "Mbake";
      entry = "${pkgs.mbake}/bin/mbake format --config .mbake.toml";
      files = "Makefile|.*\\.Makefile|Makefile\\..*|.*\\.mk";
      pass_filenames = true;
    };
    rumdl.enable = true;
    shellcheck = {
      enable = true;
      excludes = [
        ".*\.zsh$"
      ];
    };
    shfmt = {
      enable = true;
      excludes = ["^lib/"];
      # This configuration should be in sync with `[[shell]]` in .editorconfig
      settings = {
        indent = 2;
        case-indent = true;
        simplify = false;
      };
    };
    typos.enable = true;
    zizmor.enable = true;
    # keep-sorted end
  };

  profiles = {
    lint.module = {
      # More expensive hooks that we don't want to execute on every commit all the time
      git-hooks.hooks = {
        # reuse always runs on all files in the repo which takes some time.
        # Violations are very rare, so a longer feedback loop doesn't matter much.
        reuse.enable = true;
      };
    };
  };
}
