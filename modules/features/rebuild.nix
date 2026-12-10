let
  repo = "/etc/nix-darwin";
  # One program, built identically for the nightly job (system side) and the
  # justfile recipe (home side): same inputs, same store path.
  mkRebuild = pkgs: home: pkgs.writeShellApplication {
    name = "rebuild";
    runtimeInputs = [
      pkgs.git
      pkgs.jq
      pkgs.coreutils
      pkgs.python3
    ];
    text = ''
      usage() {
        echo "usage: just -g rebuild [--force]"
        echo "  Fast-forward ${repo} to origin/main and activate it if that is"
        echo "  not what is live. --force activates even when it is."
      }

      force=0
      for arg in "$@"; do
        case "$arg" in
          --force) force=1 ;;
          -h | --help) usage; exit 0 ;;
          *) usage >&2; exit 2 ;;
        esac
      done

      die() {
        echo "rebuild: $1" >&2
        exit 1
      }

      cd ${repo}
      [ "$(git symbolic-ref --quiet --short HEAD)" = main ] \
        || die "${repo} is not on main; leaving it alone"
      [ -z "$(git status --porcelain)" ] \
        || die "${repo} has uncommitted changes; leaving it alone"

      git fetch --quiet origin main
      git merge --quiet --ff-only origin/main \
        || die "main and origin/main have diverged; resolve that by hand"

      head="$(git rev-parse HEAD)"
      live="$(jq -r '.configurationRevision // empty' /run/current-system/darwin-version.json)"
      if [ "$head" = "$live" ] && [ "$force" = 0 ]; then
        echo "rebuild: up to date at ''${head:0:7}"
        exit 0
      fi

      log="${home}/Library/Logs/rebuild.log"
      status="$(mktemp "''${TMPDIR:-/tmp}/rebuild-status.XXXXXX")"
      echo "rebuild: activating ''${head:0:7}; log: $log"
      # The inner script's $1 and $2 are its own arguments, expanded there.
      # shellcheck disable=SC2016
      python3 -c 'import os, sys; os.setsid(); os.execv(sys.argv[1], sys.argv[1:])' \
        /bin/sh -c '/usr/bin/sudo -n /run/current-system/sw/bin/darwin-rebuild switch --flake "$1"; echo "$?" > "$2"' \
        sh ${repo} "$status" > "$log" 2>&1 < /dev/null &
      pid=$!

      # Waiting is only for whoever asked. If this process is killed, the
      # activation carries on and the log still says how it went.
      while kill -0 "$pid" 2>/dev/null; do sleep 2; done
      code="$(cat "$status" 2>/dev/null || echo 1)"
      rm -f "$status"
      if [ "$code" = 0 ]; then
        echo "rebuild: activated ''${head:0:7}"
      else
        tail -n 20 "$log" >&2
        die "activation failed (exit $code); see $log"
      fi
    '';
  };
in
{
  # `just -g rebuild`: bring this Mac up to date with the flake's main
  # branch, and a nightly job that does the same.
  #
  # Changes are made in one place, the Studio's checkout, and pushed. Every
  # other machine only ever fast-forwards its own /etc/nix-darwin to
  # origin/main and activates. This command is that step, shared by three
  # callers: you, Hermes acting on a laptop through its desktop app, and the
  # nightly job that catches up any machine that was offline when a change
  # landed. The program is not on PATH; the global justfile (just.nix) is
  # where it is found, and the job calls it by store path. It refuses to touch a checkout that is not a clean main, rather
  # than merging anything; local edits on a second machine are a mistake to
  # look at, not to paper over.
  #
  # It activates only when origin/main is ahead of what is live, read from
  # /run/current-system/darwin-version.json. A no-op night therefore stays a
  # no-op: activation upgrades casks, and an upgrading cask quits its app.
  #
  # Activation runs in a session of its own (setsid), not merely under nohup.
  # A cask upgrade can quit the terminal it was started from, and when the
  # change touches Hermes, activation stops Hermes' own backend job; launchd
  # kills a stopped job's whole process group, which would otherwise include
  # the activation that asked for it. In its own session it survives both.
  #
  # Darwin only for now. NixOS has system.autoUpgrade, which can take this
  # role there when a Linux host exists.
  features.rebuild.darwin =
    { config, lib, pkgs, ... }:
    let
      user = config.system.primaryUser;
      home = "/Users/${user}";
      rebuild = mkRebuild pkgs home;
    in
    {
      # 03:00, when an app quit by a cask upgrade inconveniences nobody. A
      # Mac asleep at that time runs the job when it wakes instead.
      launchd.daemons.rebuild-nightly.serviceConfig = {
        ProgramArguments = [ (lib.getExe rebuild) ];
        UserName = user;
        EnvironmentVariables.HOME = home;
        StartCalendarInterval = [ { Hour = 3; Minute = 0; } ];
        # Activation rewrites this very job when the job changes, and
        # launchd kills what remains of a job it reloads. The activation is
        # in its own session already; this keeps launchd from reaching for
        # stragglers in ours.
        AbandonProcessGroup = true;
        StandardOutPath = "${home}/Library/Logs/rebuild-nightly.log";
        StandardErrorPath = "${home}/Library/Logs/rebuild-nightly.log";
      };
    };

  # Host-included, so the recipe reaches the user's justfile through Den's
  # explicit edge from a host to its users.
  features.rebuild.provides.to-users.homeManager =
    { config, lib, pkgs, ... }:
    {
      xdg.configFile."just/justfile".text = ''
        # Fast-forward /etc/nix-darwin to origin/main and activate it if new (--force: even if not)
        rebuild *args:
            @${lib.getExe (mkRebuild pkgs config.home.homeDirectory)} {{args}}
      '';
    };
}
