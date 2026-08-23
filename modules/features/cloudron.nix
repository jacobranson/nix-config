{
  # Cloudron's CLI (`cloudron`) is only published to npm, so it can't be
  # pulled in as a nixpkgs or Homebrew package. Node.js lives in the
  # read-only nix store, so global npm installs are redirected to
  # ~/.npm-global via NPM_CONFIG_PREFIX, and that dir's bin/ is added to PATH.
  features.cloudron = {
    homeManager = { config, pkgs, lib, ... }: {
      home.packages = [ pkgs.nodejs ];

      home.sessionVariables.NPM_CONFIG_PREFIX = "${config.home.homeDirectory}/.npm-global";
      home.sessionPath = [ "${config.home.homeDirectory}/.npm-global/bin" ];

      home.activation.installCloudronCli = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${pkgs.nodejs}/bin/npm install --global --prefix "$HOME/.npm-global" cloudron
      '';
    };
  };
}
