{ inputs, ... }: {
  # NOTE: preservation is a zero-input flake, so there is nothing to `follows`.
  flake-file.inputs = {
    preservation = {
      url = "github:nix-community/preservation";
    };
  };

  features.preservation = {
    nixos = {
      imports = [
        inputs.preservation.nixosModules.preservation
      ];

      # System-level state that must survive an ephemeral root.
      #
      # This is the portable baseline only. The filesystem layout that makes the
      # root ephemeral (tmpfs `/`, plus a persistent volume mounted here with
      # `neededForBoot = true`) is disk-specific and belongs on the host aspect.
      preservation = {
        enable = true;

        preserveAt."/persist" = {
          directories = [
            # UID/GID allocation map. Without this, users are renumbered on
            # every boot and file ownership across /persist drifts.
            "/var/lib/nixos"

            # journald history.
            "/var/log"

            "/var/lib/systemd/coredump"
          ];

          files = [
            # Needed before most of userspace starts, so it has to be set up in
            # the initrd rather than by a normal mount unit.
            { file = "/etc/machine-id"; inInitrd = true; }

            # Host keys, so the VM's SSH identity is stable across reboots.
            # `how = "symlink"` deliberately leaves the mode of the link target
            # alone; sshd creates the key through the link on first boot and it
            # lands on the persistent volume with the perms sshd chose.
            # Drop these four entries if you don't run sshd.
            { file = "/etc/ssh/ssh_host_ed25519_key"; how = "symlink"; configureParent = true; }
            { file = "/etc/ssh/ssh_host_rsa_key"; how = "symlink"; configureParent = true; }
            "/etc/ssh/ssh_host_ed25519_key.pub"
            "/etc/ssh/ssh_host_rsa_key.pub"
          ];

          # Per-user mutable state goes here, keyed by username; paths are
          # relative to the user's home. Home-manager output does not need
          # preserving — it already lives in /nix and is symlinked in.
          #
          # Preservation applies default modes (0644 files, 0755 directories)
          # to anything you don't configure, so anything permission-sensitive
          # has to say so explicitly:
          #
          #   users.jacobranson.directories = [
          #     { directory = ".ssh"; mode = "0700"; }
          #     ".local/state/nix"
          #   ];
        };
      };
    };
  };
}
