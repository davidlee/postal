# postal: its tools, for dev-envs.
#
# The project states its tools and env. dev-envs builds the rest around them:
# five jails, quotient forms, and a shell with the shorthands jpi, jcl, jcx and
# jsh. So this flake names no jail, agent, form or gateway.
#
# dev-envs reads tracked files only, so `git add` what the tools need.
#
# On Linux it also packages postal-launcher, the launch commands a host installs.
{
  description = "postal: tools, for dev-envs; the launcher, for hosts";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {nixpkgs, ...}: let
    systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];
    forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

    # The broker's Lisp libraries, from nixpkgs; there is no second lockfile.
    lispLibs = ps: with ps; [fiveam jzon postmodern];
    lisp = pkgs: pkgs.sbcl.withPackages lispLibs;

    # Every tool the project's gate needs. No agents, and no Doctrine: jails and
    # shells use the host's install (DEC-128).
    tools = pkgs:
      with pkgs; [
        just
        (lisp pkgs)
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
    }
    # postal-launch reads /proc, so the launcher exists for Linux only.
    // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
      # The host's launch commands and harness functions (SL-004 design §4).
      postal-launcher = pkgs.stdenvNoCC.mkDerivation {
        pname = "postal-launcher";
        version = "0.1.0";
        src = ./.; # the flake's tracked files
        dontBuild = true;
        installPhase = ''
          install -Dm444 launcher/postal-launch.ts $out/lib/postal/postal-launch.ts
          install -Dm555 launcher/postal-launch $out/bin/postal-launch
          install -Dm555 launcher/postal-run $out/bin/postal-run
          install -Dm444 shell/postal.zsh $out/share/postal/postal.zsh
          substituteInPlace $out/bin/postal-launch --replace-fail \
            'exec node "''${0%/*}/postal-launch.ts"' \
            "exec ${pkgs.nodejs_24}/bin/node $out/lib/postal/postal-launch.ts"
        '';
        # Starts the real program once: Node, type stripping and every import load.
        doInstallCheck = true;
        installCheckPhase = ''
          status=0; $out/bin/postal-launch > /dev/null 2>&1 || status=$?
          [ "$status" -eq 2 ] # no harness: a usage error
        '';
      };

      # The broker as a program, for a user service (CHR-007). It starts as
      # `just run` does (docs/development.md), from files compiled here: the
      # store maps to itself, so a start writes no compiled files.
      postal-broker = pkgs.stdenvNoCC.mkDerivation {
        pname = "postal-broker";
        version = "0.1.0";
        src = ./broker;
        nativeBuildInputs = [pkgs.makeWrapper];
        dontBuild = true;
        installPhase = ''
          share=$out/share/postal/broker
          mkdir -p $share && cp -r . $share
          # Where ASDF finds the broker, and its compiled files beside it.
          cat > $out/share/postal/asdf.lisp <<EOF
          (require :asdf)
          (asdf:initialize-source-registry
           '(:source-registry (:directory "$share/") :inherit-configuration))
          (asdf:initialize-output-translations
           '(:output-translations ("$share/" t) :inherit-configuration))
          EOF
          HOME=$TMPDIR ${lisp pkgs}/bin/sbcl --noinform --non-interactive \
            --load $out/share/postal/asdf.lisp --eval '(asdf:load-system "postal-broker")'
          makeWrapper ${lisp pkgs}/bin/sbcl $out/bin/postal-broker --add-flags \
            "--noinform --non-interactive --load $out/share/postal/asdf.lisp --load $share/scripts/start.lisp"
        '';
        # Starts the real program once, where it can write nothing: every file
        # loads compiled, and without its settings it fails with 1, the code a
        # supervisor restarts.
        doInstallCheck = true;
        installCheckPhase = ''
          chmod -R a-w $out
          status=0; env -i HOME=/nonexistent $out/bin/postal-broker 2> err || status=$?
          cat err
          [ "$status" -eq 1 ] && grep -q 'the broker fails' err
        '';
      };
    });

    # The fallback where dev-envs does not run, such as the Mac: tools only.
    devShells = forAll (pkgs: {default = pkgs.mkShell {packages = tools pkgs;};});
  };
}
