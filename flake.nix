# postal: its tools, for dev-envs.
#
# The project states its tools and env. dev-envs builds the rest around them:
# five jails, quotient forms, and a shell with the shorthands jpi, jcl, jcx and
# jsh. So this flake names no jail, agent, form or gateway.
#
# dev-envs reads tracked files only, so `git add` what the tools need.
{
  description = "postal: tools, for dev-envs";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {nixpkgs, ...}: let
    systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];
    forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

    # The broker's Lisp libraries, from nixpkgs; there is no second lockfile.
    lispLibs = ps: with ps; [fiveam jzon postmodern];

    # Every tool the project's gate needs. No agents, and no Doctrine: jails and
    # shells use the host's install (DEC-128).
    tools = pkgs:
      with pkgs; [
        just
        (sbcl.withPackages lispLibs)
        postgresql_18 # the host's major version; `dev-db` (dev-envs) runs it
        nodejs_24 # runs TypeScript directly; eslint and tsc come from `npm ci`
        biome # the formatter; npm's binary does not start on NixOS
        git # the launcher asks it for the project and worktree
        shellcheck # lints the sh launcher scripts (`just lint-sh`)
        zsh # checks shell/postal.zsh's syntax (`just lint-sh`)
      ];
  in {
    packages = forAll (pkgs: {
      # What dev-envs builds its jails, forms and shell from, and a room's
      # `toolsPackage` in the fleet.
      dev-tools = pkgs.buildEnv {
        name = "postal-dev-tools";
        paths = tools pkgs;
        ignoreCollisions = true;
        # dev-envs refuses any other key, and any name the host's env list owns
        # (agents/dev-env.nix). `outerGitDir` is for a repository above the project.
        passthru.devEnv = {
          env = {}; # set in every jail, form and shell
          hostEnv = []; # names forwarded from the launch environment when set
        };
      };
    });

    # The fallback where dev-envs does not run, such as the Mac: tools only.
    devShells = forAll (pkgs: {default = pkgs.mkShell {packages = tools pkgs;};});
  };
}
