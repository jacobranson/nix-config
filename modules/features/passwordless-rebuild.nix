{
  # Lets the primary user run system activation without a sudo password
  # prompt. Scoped to the stable darwin-rebuild path (which resolves through
  # root-owned symlinks into the immutable Nix store) rather than to `nix`
  # or `nh` generally — both of those can run arbitrary code as root, and
  # `nh`'s own elevated calls target a fresh temp-directory path each run
  # that can't be pinned here without allowing any user process to plant a
  # substitute binary at that path.
  #
  # NOPASSWD only covers this one binary: `sudo darwin-rebuild switch ...`.
  # `nh darwin switch` still prompts for a password.
  features.passwordless-rebuild = {
    darwin = { config, ... }: {
      security.sudo.extraConfig = ''
        ${config.system.primaryUser} ALL=(ALL) NOPASSWD: /run/current-system/sw/bin/darwin-rebuild
      '';
    };
  };
}
