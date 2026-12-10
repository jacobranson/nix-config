{
  # A global justfile: `just -g` runs a recipe from any directory, and
  # `just -g` alone lists them all with their descriptions, which is the
  # point. Machine chores are found by asking, not remembered.
  #
  # The file is ~/.config/just/justfile, where `just -g` looks. Features add
  # their own recipes to it: a file's `text` is a lines option, so every
  # module's contribution is concatenated, and this one only puts the
  # listing first. A recipe that needs real logic should call a Nix-built
  # program by store path rather than inline it, so its tools are pinned
  # and shellcheck sees it (rebuild.nix does this).
  #
  # Included from the user: it is a tool of the user's, on every machine.
  features.just.homeManager =
    { pkgs, lib, ... }:
    {
      home.packages = [ pkgs.just ];

      xdg.configFile."just/justfile".text = lib.mkBefore ''
        # Machine chores, assembled from the features in /etc/nix-darwin.
        # Run one from anywhere with `just -g <recipe>`.

        # List these recipes
        default:
            @just --global-justfile --list --unsorted
      '';
    };
}
