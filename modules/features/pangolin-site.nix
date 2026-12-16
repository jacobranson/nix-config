{
  # Pangolin site connector, keeping this Mac attached to the rooster.rocks
  # Pangolin organization so public resources routed through this site —
  # hermes.rooster.rocks, pointed at the Hermes webapp on 127.0.0.1:9120 —
  # are reachable from outside without opening any port on the Mac or the
  # router: the connector dials out over WireGuard and Pangolin's proxy
  # reaches back through it.
  #
  # The site credentials are machine state, not configuration, in the same
  # spirit as forgejo-runner's registration: they live in
  # ~/.config/pangolin/site.json, the CLI's default config location, written
  # by hand from the Pangolin dashboard. The agent runs `pangolin up site`
  # with no flags, so the secret never lands in this repository, the Nix
  # store, or the process table; regenerating the secret in the dashboard
  # only means rewriting that file, never a rebuild.
  #
  # No systemd counterpart: no Linux host of this user runs a Pangolin site,
  # and the feature should carry one only when a host needs it.
  features.pangolin-site = {
    homeManager = { pkgs, config, ... }:
      let
        home = config.home.homeDirectory;
        path = builtins.concatStringsSep ":" [
          "${home}/.nix-profile/bin"
          "/etc/profiles/per-user/${config.home.username}/bin"
          "/run/current-system/sw/bin"
          "/usr/bin"
          "/bin"
          "/usr/sbin"
          "/sbin"
        ];
      in
      {
        home.packages = [ pkgs.pangolin-cli ];

        launchd.agents.pangolin-site = {
          enable = true;
          config = {
            ProgramArguments = [
              "${pkgs.pangolin-cli}/bin/pangolin"
              "up"
              "site"
            ];
            EnvironmentVariables.PATH = path;
            RunAtLoad = true;
            KeepAlive = true;
            ThrottleInterval = 15;
            StandardOutPath = "${home}/Library/Logs/pangolin-site.log";
            StandardErrorPath = "${home}/Library/Logs/pangolin-site.log";
          };
        };
      };
  };
}