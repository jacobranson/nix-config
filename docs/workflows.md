# Workflows

## Update everything

```bash
nix flake update          # all inputs
nix flake update nixpkgs  # one input
nh darwin switch .        # build, diff, activate
```

Homebrew comes along for the ride: the taps are pinned as flake inputs
(`homebrew-core`, `homebrew-cask`), and `homebrew.onActivation` has
`autoUpdate`, `upgrade` and `cleanup = "zap"`, so casks and formulae are
upgraded during activation and anything not declared is removed.

Inputs that upstream pins to a tag cannot be moved by `nix flake update` —
`brew-src` is pinned to a tag by `nix-homebrew`, so `modules/features/homebrew.nix`
overrides it with a `follows`. Drop that override when upstream catches up.

## Rebuild and activate

```bash
sudo darwin-rebuild switch --flake .   # passwordless
nh darwin switch .                     # same, with a package diff
nh darwin switch . --dry               # build and diff only, no activation
```

`nh` needs `NH_ELEVATION_STRATEGY` in the environment, which arrives through
`/etc/zshenv`. A shell started *before* the generation that introduced it will
not have it, because `/etc/zshenv` skips re-sourcing when
`__NIX_DARWIN_SET_ENVIRONMENT_DONE` is already set. Open a new terminal, or
export it by hand for that session.

## Roll back

```bash
sudo darwin-rebuild --list-generations
sudo darwin-rebuild --rollback         # previous generation
nh os rollback                         # NixOS only
```

Every activation is a generation, so an unwanted change is reversible rather
than something to repair by hand.

## Who can activate, and the audit trail

`modules/features/passwordless-rebuild.nix` gives the primary user NOPASSWD on
two paths: the platform's own rebuild tool, and a wrapper that `nh` elevates
through. The point is unattended activation — an agent can finish a change
without stopping for a password.

It is not a privilege boundary: anyone who can activate a configuration they
built can run code as root by construction, exactly as
`darwin-rebuild switch --flake <anything>` already allowed. What it buys is a
pinned root-owned target, an argv that cannot be bent into running something
else, and a record:

```bash
cat /var/log/nh-elevate.log   # one line per allowed or refused invocation
cat /run/current-system/darwin-version.json   # which commit is live
```

`configurationRevision` in that JSON is only meaningful when the working tree
is clean at activation time, so commit before the final switch if you want the
generation to point at something real.

## Add a package

- **Nix, system-wide**: `environment.systemPackages` in a `darwin`/`os` module.
- **Nix, user**: `home.packages` or a `programs.<name>` module under
  `homeManager`.
- **Homebrew cask**: `darwin.homebrew.casks` in a feature, then include that
  feature. GUI apps live here; `cleanup = "zap"` means an undeclared cask is
  removed on the next activation.

## Add a feature

1. Create `modules/features/<name>.nix` declaring `features.<name>`.
2. `git add` it — an untracked file is invisible to Nix.
3. Include it from `modules/hosts/<host>.nix` or `modules/users/<user>.nix`.
4. If it needs a new flake input, declare `flake-file.inputs` in that same
   module and run `nix run .#write-flake`.

## Build for Linux

`modules/features/linux-builder.nix` runs an ephemeral aarch64-linux NixOS VM
under launchd, so `nix build` for that system works from here. Useful for
checking that shared `os` modules actually build on Linux:

```bash
nix build --impure --expr '(import <nixpkgs> { system = "aarch64-linux"; }).hello'
```

The VM starts on demand and its disk is discarded on every start, so there is
no first-time setup and nothing to clean up. `sudo launchctl stop
org.nixos.linux-builder` stops it.

Apple Silicon cannot build `x86_64-linux` this way.
