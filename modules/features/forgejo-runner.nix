{
  # A Forgejo Actions runner for forge.waxwing.studio, kept alive by launchd.
  #
  # Registration is machine state, not configuration: `~/.forgejo-runner/.runner`
  # holds the runner's token and `config.yml` sits beside it, both written by
  # `forgejo-runner register` and edited by hand. This module only supplies the
  # binary and the agents, so re-registering never needs a rebuild.
  #
  # Jobs run in containers (the runner's only label is `docker://…`), so Colima
  # has to be up first. features/docker deliberately leaves Colima off at login;
  # a host that runs CI needs it on, so the runner brings its own agent for it.
  # The runner may start before the VM's socket exists, exit, and be restarted
  # by KeepAlive a few seconds later — harmless, and simpler than ordering them.
  features.forgejo-runner = {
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
        home.packages = [ pkgs.forgejo-runner ];

        launchd.agents.colima = {
          enable = true;
          config = {
            ProgramArguments = [ "${pkgs.colima}/bin/colima" "start" "--foreground" ];
            EnvironmentVariables.PATH = path;
            RunAtLoad = true;
            KeepAlive = true;
            StandardOutPath = "${home}/Library/Logs/colima.log";
            StandardErrorPath = "${home}/Library/Logs/colima.log";
          };
        };

        launchd.agents.forgejo-runner = {
          enable = true;
          config = {
            ProgramArguments = [
              "${pkgs.forgejo-runner}/bin/forgejo-runner"
              "daemon"
              "--config"
              "${home}/.forgejo-runner/config.yml"
            ];
            # config.yml names the registration as the relative path `.runner`.
            WorkingDirectory = "${home}/.forgejo-runner";
            EnvironmentVariables = {
              PATH = path;
              DOCKER_HOST = "unix://${home}/.colima/default/docker.sock";
            };
            RunAtLoad = true;
            KeepAlive = true;
            ThrottleInterval = 15;
            StandardOutPath = "${home}/Library/Logs/forgejo-runner.log";
            StandardErrorPath = "${home}/Library/Logs/forgejo-runner.log";
          };
        };
      };
  };
}
