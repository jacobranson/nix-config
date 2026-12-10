{
  # Lets a user activate system configurations without a sudo password prompt,
  # on both nix-darwin and NixOS.
  #
  # Scoped to the stable rebuild-tool path (`darwin-rebuild` / `nixos-rebuild`,
  # which resolve through root-owned symlinks into the immutable Nix store)
  # rather than to `nix` or `nh` generally — both of those can run arbitrary
  # code as root, and `nh`'s own elevated calls target paths that can't be
  # pinned in sudoers without letting any user process plant a substitute
  # binary at that path.
  #
  # `nh` is covered too, but indirectly: it elevates through `env` with a
  # build-specific path in the argv, which no sudoers pattern can match safely
  # (`sudo env /bin/sh nix build …` would satisfy any such pattern and run a
  # script named `nix` from the cwd as root). So instead of widening sudoers,
  # `NH_ELEVATION_STRATEGY` points `nh` at a wrapper whose root half lives at
  # one pinned path and vets its own argv, allowing only the commands `nh`
  # actually needs:
  #
  #   darwin   <toplevel>/sw/bin/darwin-rebuild activate
  #   nixos    <toplevel>/bin/switch-to-configuration {switch,boot,test}
  #   nixos    ln -sfn <system generation link> /nix/var/nix/profiles/system
  #   both     nix build --no-link --profile /nix/var/nix/profiles/system <path>
  #
  # Anything else `nh` tries to elevate — `nh clean all` re-execs nh itself as
  # root, for instance — is routed to an ordinary sudo that prompts, so this
  # strategy is never worse than the plain sudo it replaces.
  #
  # Scoped per user rather than per host, so include it from a user aspect —
  # it grants a privilege to one named account. The grant itself is host
  # configuration, so it reaches the host through `provides.to-hosts`, the
  # explicit edge from a user to the hosts it lives on. A bare `os` key on a
  # user-included aspect reaches the host only through Den's transition
  # default, which ends 2027-01-01 (denful/den#694).
  features.passwordless-rebuild =
    { user, host, ... }:
    {
      name = "passwordless-rebuild(${user.userName}@${host.name})";

      provides.to-hosts.os =
        { config, lib, pkgs, ... }:
        let
          inherit (pkgs.stdenv.hostPlatform) isDarwin;

          # NixOS keeps its setuid sudo in the wrappers directory; on darwin it
          # is the one Apple ships.
          sudo = if isDarwin then "/usr/bin/sudo" else "/run/wrappers/bin/sudo";

          # Root-owned, world-readable: the point is a record the invoking user
          # can read back without root, since the whole arrangement exists to
          # let automation activate unattended. One short line per invocation,
          # so it needs no rotation.
          logFile = "/var/log/nh-elevate.log";

          # The platform's own rebuild entry point, which gets a NOPASSWD rule
          # of its own so there is a way to activate without `nh` at all.
          rebuildTool = if isDarwin then "darwin-rebuild" else "nixos-rebuild";

          # Never inherited from the caller — see the PATH note in the script.
          pinnedPath = lib.concatStringsSep ":" (
            [
              "/run/current-system/sw/bin"
              "/nix/var/nix/profiles/default/bin"
            ]
            ++ lib.optional (!isDarwin) "/run/wrappers/bin"
            ++ [
              "/usr/bin"
              "/bin"
              "/usr/sbin"
              "/sbin"
            ]
          );

          # Environment variables worth forwarding to the elevated command.
          # None of them can redirect which binary runs. `nh` sets the two
          # NIXOS_* ones for bootloader installation and check-skipping.
          envAllowList =
            [
              "USER"
              "HOME"
              "NIX_PATH"
              "NIX_SSL_CERT_FILE"
            ]
            ++ lib.optionals (!isDarwin) [
              "NIXOS_INSTALL_BOOTLOADER"
              "NIXOS_NO_CHECK"
            ];

          # `darwin-rebuild activate` derives the configuration to activate from
          # its own $0, by stripping /sw/bin/darwin-rebuild — so resolve the
          # toplevel and re-enter through it, keeping that suffix intact.
          # Resolving here also means the path we exec can't be swapped after
          # the check.
          darwinActivation = ''
            */sw/bin/darwin-rebuild)
              [ "$#" -eq 1 ] && [ "$1" = activate ] \
                || die "only 'darwin-rebuild activate' is allowed, got 'darwin-rebuild $*'"
              toplevel="$(readlink -f -- "''${program%/sw/bin/darwin-rebuild}")" \
                || die "configuration does not resolve"
              inStore "$toplevel" || die "configuration '$toplevel' is outside /nix/store"
              [ -x "$toplevel/sw/bin/darwin-rebuild" ] \
                || die "'$toplevel' has no darwin-rebuild"
              logEvent "allowed action=darwin-activate toplevel=$toplevel"
              exec env -i "''${envArgs[@]}" "$toplevel/sw/bin/darwin-rebuild" activate
              ;;
          '';

          # The NixOS counterpart needs no such dance: switch-to-configuration
          # is a wrapper with its own --set TOPLEVEL baked in at build time, so
          # a store-resident one can only ever activate the configuration it was
          # built for. `nh` canonicalises the path before elevating, and a
          # specialisation's copy lives in the store too, so both arrive here as
          # store paths already. `switch` is accepted alongside the test/boot
          # pair `nh os switch` actually uses, since `nixos-rebuild` style
          # activation goes through the same binary.
          nixosActivation = ''
            */bin/switch-to-configuration)
              [ "$#" -eq 1 ] || die "only one action is allowed, got 'switch-to-configuration $*'"
              case "$1" in
                switch | boot | test) ;;
                *) die "action '$1' is not allowed" ;;
              esac
              activator="$(readlink -f -- "$program")" || die "activation script does not resolve"
              inStore "$activator" || die "activation script '$activator' is outside /nix/store"
              logEvent "allowed action=switch-to-configuration:$1 activator=$activator"
              exec env -i "''${envArgs[@]}" "$activator" "$1"
              ;;
          '';

          # `nh os rollback` moves the system profile symlink itself before
          # activating, and again to undo it if activation fails. Tight on its
          # own, unlike the branches above: /nix/var/nix/profiles is root-owned,
          # so the generation link being pointed at cannot have been planted.
          nixosRollback = ''
            ln | */bin/ln)
              [ "$#" -eq 3 ] || die "only 'ln -sfn <generation> <profile>' is allowed, got 'ln $*'"
              [ "$1" = -sfn ] || die "only 'ln -sfn' is allowed, got 'ln $*'"
              [ "$3" = /nix/var/nix/profiles/system ] \
                || die "only the system profile may be moved, got: $3"
              generation="''${2#/nix/var/nix/profiles/system-}"
              generation="''${generation%-link}"
              case "$2:$generation" in
                /nix/var/nix/profiles/system-*-link:*[!0-9]* | /nix/var/nix/profiles/system-*-link:) \
                  die "'$2' is not a system generation link" ;;
                /nix/var/nix/profiles/system-*-link:*) ;;
                *) die "'$2' is not a system generation link" ;;
              esac
              [ -L "$2" ] || die "'$2' is not an existing generation link"
              logEvent "allowed action=rollback generation=$2"
              exec env -i "''${envArgs[@]}" ${lib.getExe' pkgs.coreutils "ln"} \
                -sfn "$2" /nix/var/nix/profiles/system
              ;;
          '';

          # Shared by both halves: the root half dispatches on these, and the
          # user half uses them to decide whether a command is worth trying
          # without a password at all.
          programPatterns =
            [
              "nix"
              "*/bin/nix"
            ]
            ++ (
              if isDarwin then
                [ "*/sw/bin/darwin-rebuild" ]
              else
                [
                  "*/bin/switch-to-configuration"
                  "ln"
                  "*/bin/ln"
                ]
            );

          # The user-facing half. Only ever reachable as the unprivileged user,
          # so its own path needs no pinning; it exists to pick between a
          # passwordless `sudo -n` into the vetting wrapper and a plain sudo
          # that prompts.
          #
          # This classification is routing, not enforcement — the root half
          # re-derives it from scratch and is the only thing that decides what
          # actually runs.
          nh-elevate = pkgs.writeShellApplication {
            name = "nh-elevate";
            text = ''
              args=("$@")
              next=0

              case "''${args[0]:-}" in
                env | */env) next=1 ;;
              esac

              while [ "$next" -lt "''${#args[@]}" ]; do
                case "''${args[$next]}" in
                  [A-Za-z_]*=*) next=$((next + 1)) ;;
                  *) break ;;
                esac
              done

              case "''${args[$next]:-}" in
                ${lib.concatStringsSep " | " programPatterns})
                  exec ${sudo} -n /run/current-system/sw/bin/nh-elevate-root "$@"
                  ;;
              esac

              # Not something the root half would accept. Elevate it the way
              # `nh` would have without this strategy configured.
              exec ${sudo} "$@"
            '';
          };

          # The root half, and the only thing sudoers grants NOPASSWD. `nh`
          # calls an elevation program as `<prog> env VAR=VAL… CMD ARG…`, so
          # this parses that shape and refuses anything outside the allow-list.
          #
          # This is not a privilege boundary — a user who can activate a
          # configuration they built can run code as root by construction, the
          # same as with `darwin-rebuild switch --flake` or `nixos-rebuild
          # switch`. What it does buy is that the NOPASSWD target is a single
          # root-owned path, and that the elevated argv can't be bent into
          # running something else.
          nh-elevate-root = pkgs.writeShellApplication {
            name = "nh-elevate-root";
            runtimeInputs = [ pkgs.coreutils ];
            text = ''
              # What the caller asked for, before any shifting, so a refusal
              # records the whole attempt.
              requested="$*"

              logEvent() {
                printf '%s user=%s %s\n' \
                  "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "''${SUDO_USER:-unknown}" "$1" \
                  >>${logFile} 2>/dev/null || true
              }

              die() {
                logEvent "refused reason=$(printf '%s' "$1" | tr -d '\n') argv=$requested"
                printf 'nh-elevate-root: refusing to run: %s\n' "$1" >&2
                exit 1
              }

              inStore() {
                case "$1" in
                  /nix/store/*) return 0 ;;
                  *) return 1 ;;
                esac
              }

              [ "$(id -u)" -eq 0 ] || die "not running as root"
              [ "$#" -gt 0 ] || die "no command given"

              case "$1" in
                env | */env) shift ;;
                *) die "expected 'env' as the first argument, got '$1'" ;;
              esac

              # Rebuild the environment from an allow-list. A caller-supplied
              # PATH is dropped on purpose: inheriting it would let root resolve
              # binaries out of a user-writable directory.
              envArgs=()
              while [ "$#" -gt 0 ]; do
                case "$1" in
                  ${lib.concatMapStringsSep " | " (v: "${v}=*") envAllowList})
                    envArgs+=("$1")
                    shift
                    ;;
                  [A-Za-z_]*=*) shift ;;
                  *) break ;;
                esac
              done
              envArgs+=("PATH=${pinnedPath}")
              # Set by our own sudo, not by the caller. The activation script
              # needs it to drop back to the invoking user.
              [ -n "''${SUDO_USER:-}" ] && envArgs+=("SUDO_USER=$SUDO_USER")

              [ "$#" -gt 0 ] || die "no program after the environment assignments"
              program="$1"
              shift

              case "$program" in
                nix | */bin/nix)
                  # Pointing the system profile at an already-built toplevel.
                  # Flags are allow-listed rather than passed through: --option,
                  # --builders and friends would each be a way to run code as
                  # root under cover of a permitted command.
                  [ "$#" -gt 0 ] && [ "$1" = build ] || die "only 'nix build' is allowed, got 'nix $*'"
                  shift
                  target=""
                  while [ "$#" -gt 0 ]; do
                    case "$1" in
                      --no-link) shift ;;
                      --profile)
                        [ "''${2:-}" = /nix/var/nix/profiles/system ] \
                          || die "only the system profile may be set, got: ''${2:-}"
                        shift 2
                        ;;
                      -*) die "flag '$1' is not allowed" ;;
                      *)
                        [ -z "$target" ] || die "more than one build target"
                        target="$1"
                        shift
                        ;;
                    esac
                  done
                  [ -n "$target" ] || die "no build target"
                  target="$(readlink -f -- "$target")" || die "target does not resolve"
                  inStore "$target" || die "target '$target' is outside /nix/store"
                  logEvent "allowed action=set-system-profile target=$target"
                  exec env -i "''${envArgs[@]}" ${lib.getExe' config.nix.package "nix"} \
                    build --no-link --profile /nix/var/nix/profiles/system "$target"
                  ;;

                ${if isDarwin then darwinActivation else nixosActivation + nixosRollback}
                *) die "program '$program' is not allowed" ;;
              esac
            '';
          };
        in
        {
          environment.systemPackages = [
            nh-elevate
            nh-elevate-root
          ];

          environment.variables.NH_ELEVATION_STRATEGY = "/run/current-system/sw/bin/nh-elevate";

          # NOPASSWD covers only these two binaries: the platform's own rebuild
          # tool, and the vetting wrapper that `nh` elevates through.
          security.sudo.extraConfig = ''
            ${user.userName} ALL=(ALL) NOPASSWD: /run/current-system/sw/bin/${rebuildTool}
            ${user.userName} ALL=(ALL) NOPASSWD: /run/current-system/sw/bin/nh-elevate-root
          '';

          # `security.sudo` is the only sudo nix-darwin has, but NixOS can be
          # running sudo-rs instead, where these rules would be written to a
          # file nothing reads. Kept as a constant key with a conditional
          # value: a key set that varies with `pkgs` sends the module system
          # into infinite recursion, since resolving `pkgs` needs `config`.
          assertions = lib.optionals (!isDarwin) [
            {
              assertion = config.security.sudo.enable;
              message =
                "passwordless-rebuild writes security.sudo.extraConfig, which is "
                + "inert unless security.sudo.enable is true (sudo-rs users need "
                + "their own rule for /run/current-system/sw/bin/nh-elevate-root).";
            }
          ];
        };
    };
}
