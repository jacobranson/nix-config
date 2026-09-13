{
  # An aarch64-linux builder, so this Mac can build Linux derivations at all.
  #
  # nix-darwin runs a small NixOS virtual machine through launchd and registers
  # it in `nix.buildMachines`, so `nix build` for aarch64-linux simply works
  # rather than failing with an unsupported-system error.
  #
  # It exists for the NixOS side of the fleet, which lives in `lair`: building
  # the installer ISO there needs a Linux machine, and without one the first SSH
  # into any new machine begins with somebody typing at a console. It is not
  # needed to build those machines themselves — a machine that exists builds its
  # own closure.
  #
  # aarch64-linux only. Apple Silicon virtualises its own architecture and does
  # not emulate x86_64, so an x86_64-linux closure is not buildable here by any
  # route short of qemu-user emulation.
  #
  # First-time setup: none. launchd starts it on demand and it is substitutable
  # from cache. `sudo launchctl stop org.nixos.linux-builder` stops it.
  features.linux-builder = {
    darwin = _: {
      nix.linux-builder = {
        enable = true;

        # Discard the builder's disk image on every start. It holds nothing
        # worth keeping — everything it produces lands in this machine's store —
        # and a builder that accumulates state is a machine nobody is
        # configuring.
        ephemeral = true;

        # It is a virtual machine on a workstation that is also being used.
        maxJobs = 4;
      };
    };
  };
}
