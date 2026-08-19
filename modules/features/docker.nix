{
  # Docker CLI backed by Colima (a Lima-managed Linux VM), rather than the
  # Docker Desktop cask — no license restrictions, fully nix-managed.
  #
  # First-time setup: run `colima start` once to create and boot the VM.
  # It sets up the `colima` docker context automatically, so `docker`, thereafter
  # just works. It does not start automatically on login.
  features.docker = {
    homeManager = { pkgs, ... }: {
      home.packages = [
        pkgs.colima
        pkgs.docker
        pkgs.docker-compose
        pkgs.docker-buildx
      ];

      # Registers buildx as a `docker buildx` CLI plugin; docker-compose is
      # already usable directly as `docker-compose` without this.
      home.file.".docker/cli-plugins/docker-buildx".source =
        "${pkgs.docker-buildx}/bin/docker-buildx";
    };
  };
}
