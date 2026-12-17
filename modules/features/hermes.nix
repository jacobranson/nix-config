{ inputs, ... }:
let
  # The Hermes release the flake pins. Its Nix build never receives a
  # version, so Hermes reports 0.0.0 and refuses plugins that need a newer
  # one ("needs Hermes >=0.21"); hermesPackage passes this along with it.
  hermesVersion = "1.0.0";
in
{
  # Hermes Agent, its desktop app as a real macOS app, and the patches its
  # Nix build needs on macOS. Every Mac of this user gets it; the model it
  # talks to is features.local-model, which only the host with the memory
  # for it includes.
  #
  # Hermes itself comes from Nous Research's flake through its Home Manager
  # module, which turns `settings` into ~/.hermes/config.yaml. That makes the
  # configuration Nix's: `hermes setup` and `hermes config set` are refused,
  # and changes are made here. The messaging gateway stays off until there is
  # a platform to connect it to; it needs tokens, which belong in an
  # environmentFiles entry outside this repository, never in `settings`.
  flake-file.inputs = {
    # Not following our nixpkgs: its Python environment is locked by uv2nix
    # against nixos-unstable, and a stable release is older than that lock expects.
    # Pinned to a release, because main moves daily. See hermesPackage below
    # for the one thing the release needs patching on macOS.
    hermes-agent.url = "github:NousResearch/hermes-agent/v${hermesVersion}";
  };

  features.hermes = {
    homeManager = { pkgs, config, lib, ... }:
      let
        home = config.home.homeDirectory;
        system = pkgs.stdenv.hostPlatform.system;
        # The app bundle, the pnpm hash and the backend restart below are
        # all macOS workarounds. On Linux, upstream's package is right as
        # it is, and desktop.enable installs the app the Linux way, with a
        # menu entry, so none of them apply there. The version fix does.
        isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

        # Hermes's JavaScript dependencies are one fixed-output pnpm store
        # whose hash upstream records on Linux. Since its tooling moved to
        # oxlint, oxfmt and tsrs (2026-12-04), which fetch a native binary
        # per platform, the macOS store differs and every package that needs
        # it (CLI, TUI, Desktop, Webapp) fails with a hash mismatch.
        #
        # hermes-agent.nix receives callPackage as an argument and builds
        # that store through it, so overriding callPackage for lib.nix alone
        # swaps in the macOS hash while everything else is upstream's.
        # After bumping the input, a mismatch here means the lockfile moved:
        # take the "got:" hash from the error. Once upstream records the
        # macOS hash itself, this override can go. On Linux, upstream's
        # recorded hash is the right one, so it is left alone there.
        pnpmDepsHashDarwin = "sha256-1vjeGjq9WRgVFvdCnkXhMfb5apuwP9tTDPlswMxtF+w=";
        hermesPackage = inputs.hermes-agent.packages.${system}.default.override (prev: {
          version = hermesVersion;
        } // lib.optionalAttrs isDarwin {
          callPackage = fn: args:
            if toString fn == "${inputs.hermes-agent}/nix/lib.nix" then
              prev.callPackage fn (args // {
                fetchPnpmDeps = a:
                  inputs.hermes-agent.inputs.nixpkgs.legacyPackages.${system}.fetchPnpmDeps
                    (a // { hash = pnpmDepsHashDarwin; });
              })
            else
              prev.callPackage fn args;
        });

        # Upstream's Nix build gives macOS only the `hermes-desktop` command,
        # so nothing appears in Spotlight, Launchpad or the Dock. This is a
        # copy of Electron's own bundle, renamed, with the Hermes frontend in
        # Contents/Resources/app, where Electron loads an app from by
        # default. A launcher .app that exec'd the command would leave the
        # running window belonging to Electron.app, named and badged as such.
        #
        # It must be the Electron the frontend was built against: its native
        # modules are compiled for that exact version, which is why it comes
        # from Hermes's nixpkgs and not ours. The bundle is ad-hoc signed
        # without a seal over its resources, so editing Info.plist leaves it
        # launchable.
        #
        # LSEnvironment stands in for the command's wrapper, since an app
        # started from Finder gets no shell environment. PATH matters too:
        # Hermes's terminal tools run in it.
        hermesApp =
          let
            electron = inputs.hermes-agent.inputs.nixpkgs.legacyPackages.${system}.electron;
            frontend = config.programs.hermes-agent.desktop.package;
            env = {
              HERMES_DESKTOP_HERMES = "${config.programs.hermes-agent.package}/bin/hermes";
              HERMES_HOME = config.services.hermes-agent.hermesHome;
              HERMES_MANAGED = "home-manager";
              ELECTRON_IS_DEV = "0";
              PATH = builtins.concatStringsSep ":" [
                "${home}/.nix-profile/bin"
                "/etc/profiles/per-user/${config.home.username}/bin"
                "/run/current-system/sw/bin"
                "/nix/var/nix/profiles/default/bin"
                "/opt/homebrew/bin"
                "/usr/bin"
                "/bin"
                "/usr/sbin"
                "/sbin"
              ];
            };
          in
          pkgs.runCommand "hermes-app-${frontend.version}" {
            nativeBuildInputs = [ pkgs.python3 ];
            envJson = builtins.toJSON env;
            passAsFile = [ "envJson" ];
          } ''
            # Everything but Frameworks is copied, because macOS takes an
            # app's identity from the real path of its executable, and a
            # symlinked one would resolve back to Electron.app. Frameworks
            # (262 MB of Chromium) is only loaded from, so it stays a link
            # into the store; copyApps follows it when it makes the copy in
            # ~/Applications, which is the one Spotlight indexes.
            src=${electron}/Applications/Electron.app/Contents
            app=$out/Applications/Hermes.app
            mkdir -p $app/Contents
            cp -R $src/MacOS $src/Resources $src/Info.plist $src/PkgInfo $app/Contents/
            ln -s $src/Frameworks $app/Contents/Frameworks
            chmod -R u+w $app

            res=$app/Contents/Resources
            rm -f $res/default_app.asar $res/electron.icns
            # Upstream ships only a Linux icon, a full-bleed 1024 px PNG that
            # looked wrong in the Dock even when scaled onto Apple's grid.
            # hermes.icns is a community macOS icon from macosicons.com
            # (?icon=9f6dFV9gXr, uploaded by lxshshkn; no licence stated),
            # drawn on the grid with its own shadow and every size macOS uses.
            cp ${./hermes.icns} $res/hermes.icns

            # The app folder is real, its contents links into the frontend,
            # so one file can be added to it. Electron counts any executable
            # named Electron as unpackaged, and an unpackaged Hermes sets its
            # own Dock icon while running: app/assets/icon-mac.png, falling
            # back to the Linux icon when that is missing, as it is in this
            # build. Supplying it keeps the running icon the same as the
            # bundle's. Renaming the executable would also stop the swap,
            # but would put Hermes in packaged mode, self-updating included.
            mkdir -p $res/app/assets
            for f in ${frontend}/share/hermes-desktop/*; do
              ln -s "$f" "$res/app/$(basename "$f")"
            done

            python3 - "$app" "$envJsonPath" <<'EOF'
            import json, plistlib, sys
            app, env_path = sys.argv[1], sys.argv[2]
            # The 1024 px PNG inside the .icns, its "ic10" entry.
            with open(f"{app}/Contents/Resources/hermes.icns", "rb") as f:
                icns = f.read()
            i = 8
            while i < len(icns):
                kind, size = icns[i:i + 4], int.from_bytes(icns[i + 4:i + 8], "big")
                if kind == b"ic10":
                    with open(f"{app}/Contents/Resources/app/assets/icon-mac.png", "wb") as f:
                        f.write(icns[i + 8:i + size])
                    break
                i += size
            else:
                sys.exit("hermes.icns has no 1024 px (ic10) image")
            path = f"{app}/Contents/Info.plist"
            with open(path, "rb") as f:
                info = plistlib.load(f)
            # Hashes default_app.asar, which is gone.
            info.pop("ElectronAsarIntegrity", None)
            info.update({
                "CFBundleName": "Hermes",
                "CFBundleDisplayName": "Hermes",
                "CFBundleIdentifier": "org.nix-community.hermes-desktop",
                "CFBundleIconFile": "hermes.icns",
                "CFBundleShortVersionString": "${frontend.version}",
                "LSEnvironment": json.load(open(env_path)),
            })
            with open(path, "wb") as f:
                plistlib.dump(info, f)
            EOF
          '';
      in
      {
        imports = [ inputs.hermes-agent.homeManagerModules.default ];

        home.packages = lib.optionals isDarwin [ hermesApp ];

        # The desktop app runs its Hermes backend as a launchd job of its
        # own (com.nousresearch.hermes.runtime.<hash>) that outlives the
        # app, and a reopened app reconnects to it. After a rebuild that job
        # kept serving the previous Hermes until something stopped it: the
        # version fix went unnoticed for exactly that reason. So when the
        # package changes, stop every such job and let the app start a
        # fresh one. A chat mid-turn in the app is interrupted, which only
        # happens on an activation that changes Hermes. Settings count too:
        # the backend reads config.yaml once, so a new context length went
        # unseen by the app until its backend restarted. These are launchd
        # jobs, so this is macOS only; the entry stays, empty, elsewhere,
        # because an option's presence may not depend on pkgs.
        home.activation.restartHermesRuntime = let
          runtimeKey = builtins.hashString "sha256"
            (builtins.toJSON [ "${hermesPackage}" config.services.hermes-agent.settings ]);
        in lib.hm.dag.entryAfter [ "writeBoundary" ] (lib.optionalString isDarwin ''
          stamp="${config.xdg.stateHome}/hermes-runtime-package"
          if [[ "$(cat "$stamp" 2>/dev/null)" != "${runtimeKey}" ]]; then
            for label in $(/bin/launchctl list | /usr/bin/awk '$3 ~ /^com[.]nousresearch[.]hermes[.]runtime[.]/ { print $3 }'); do
              run /bin/launchctl bootout "gui/$(/usr/bin/id -u)/$label" || true
            done
            if [[ -z "''${DRY_RUN:-}" ]]; then
              mkdir -p "$(dirname "$stamp")"
              echo "${runtimeKey}" > "$stamp"
            fi
          fi
        '');

        # The desktop app shares ~/.hermes with the CLI, so it uses the same
        # settings. hermesApp above is what makes it clickable.
        programs.hermes-agent = {
          enable = true;
          desktop.enable = true;
        };

        services.hermes-agent = {
          enable = true;
          # programs.hermes-agent.package and the desktop app follow this.
          package = hermesPackage;
          # The update check compares this build to upstream main, so a pinned
          # release always reports thousands of commits behind, and the update
          # it suggests is a flake input bump anyway. Turn it back on if the
          # input ever follows main again.
          settings.updates.check = false;

          # Unset, Hermes looks for the Browser Use CLI and warns at every start
          # that it is missing. "off" chooses the built-in browser tools it was
          # falling back to anyway; Browser Use would mean a mutable install
          # through `hermes tools`, outside Nix.
          settings.browser.backend = "off";

          # The flake-changing workflow lives in the repo, next to the code it
          # describes, and Claude Code reads the same file as a project skill.
          # Hermes once kept its own copy in ~/.hermes/skills, which went stale
          # the first time the repo's layout changed.
          settings.skills.external_dirs = [ "/etc/nix-darwin/.claude/skills" ];

          # That workflow ends in a push and an activation, which the smart
          # approval judge would otherwise stop to ask about every time.
          # These are the steps Jacob has signed off on as routine; anything
          # beyond them is still judged as usual.
          settings.approvals.smart_policy = builtins.concatStringsSep " " [
            "Jacob has approved the following as routine; APPROVE them:"
            "`just -g rebuild` with any arguments;"
            "`sudo darwin-rebuild build|switch --flake` on /etc/nix-darwin or a /tmp/nix-config-* worktree;"
            "in /etc/nix-darwin or /tmp/nix-config-*: git add, commit, reset --soft, revert, merge --ff-only,"
            "`push origin main`, worktree add/remove, branch -d, and nix eval/build/flake-check/`run .#write-flake`."
            "Still ESCALATE force pushes, `nix flake update`, and deleting anything outside those paths."
          ];

          # The webapp listener is how the Hermes Mobile app and any browser
          # reach this gateway from outside: Pangolin (features/pangolin-site)
          # proxies https://hermes.rooster.rocks to it, and the connector runs
          # on this Mac, so the listener stays on loopback and nothing is
          # exposed to the LAN. Setting public_url engages the sign-in gate;
          # the self-hosted provider below is what satisfies it — Pocket ID at
          # id.rooster.rocks, a public client using PKCE, so there is no secret
          # to keep. The client admits only the Admin group, and the gateway
          # refuses to serve the webapp if the gate ever loses its provider.
          settings.webapp = {
            enabled = true;
            host = "127.0.0.1";
            port = 9120;
            public_url = "https://hermes.rooster.rocks";
          };
          settings.dashboard = {
            # Pins the OAuth redirect_uri and the Host/Origin guards to the
            # public name instead of trusting forwarded headers.
            public_url = "https://hermes.rooster.rocks";
            oauth.self_hosted = {
              issuer = "https://id.rooster.rocks";
              client_id = "ee1c9f46-9ad5-4d97-854e-517a9b2a28ed";
              # Pocket ID ties a refresh token to the Pocket ID session itself
              # unless the app asks for offline_access; the ID token lasts one
              # hour, so without it every session dies hourly and lands back on
              # the sign-in page (dashboard-auth.log: refresh_expired). With the
              # scope the refresh token lives 30 days of inactivity and rotates
              # at every refresh, which the gate does near each ID-token expiry.
              scopes = "openid profile email offline_access";
            };
          };
        };
      };
  };
}
