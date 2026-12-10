let
  # Built from a plain shell file, so it reads, edits and tests as one, while
  # the installed copy keeps its tools pinned to the flake's lock, is
  # shellchecked at build time, and lives in the store, where the git merge
  # it performs cannot rewrite it mid-run. Built identically for the nightly
  # job and the justfile recipe, so both are one store path.
  mkRebuild = pkgs: pkgs.writeShellApplication {
    name = "rebuild";
    runtimeInputs = [
      pkgs.git
      pkgs.jq
      pkgs.coreutils
      pkgs.python3
    ];
    text = builtins.readFile ../../scripts/rebuild.sh;
  };
in
{
  # `just -g rebuild`: bring this Mac up to date with the flake's main
  # branch, and a nightly job that does the same. What it does and why is in
  # scripts/rebuild.sh; this module installs it.
  #
  # Changes are made in one place, the Studio's checkout, and pushed. Every
  # other machine only ever fast-forwards its own /etc/nix-darwin and
  # activates. This command is that step, shared by three callers: you,
  # Hermes acting on a laptop through its desktop app, and the nightly job
  # that catches up a machine that was offline when a change landed. It is
  # not on PATH: the global justfile (just.nix) is where it is found, and
  # the job calls it by store path.
  #
  # Darwin only for now. NixOS has system.autoUpgrade, which can take this
  # role there when a Linux host exists.
  features.rebuild.darwin =
    { config, lib, pkgs, ... }:
    let
      user = config.system.primaryUser;
      home = "/Users/${user}";
      rebuild = mkRebuild pkgs;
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
    { lib, pkgs, ... }:
    {
      xdg.configFile."just/justfile".text = ''
        # Fast-forward /etc/nix-darwin to origin/main and activate it if new (--force: even if not)
        rebuild *args:
            @${lib.getExe (mkRebuild pkgs)} {{args}}
      '';
    };
}
