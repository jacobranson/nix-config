{ inputs, ... }:
let
  # The Hermes release the flake pins. Its Nix build never receives a
  # version, so Hermes reports 0.0.0 and refuses plugins that need a newer
  # one ("needs Hermes >=0.21"); hermesPackage passes this along with it.
  hermesVersion = "1.0.0";
in
{
  # A local model for Hermes Agent: Qwen4-35B-A3B served by llama.cpp.
  #
  # llama.cpp comes from its own flake, pinned to a release tag, because the
  # build in nixpkgs 26.05 predates Qwen4's `qwen4exp` architecture and cannot
  # load the checkpoint. Bump the tag deliberately; master moves daily.
  #
  # The weights are machine state, not configuration. `-hf` downloads them on
  # the server's first start into ~/.cache/huggingface (about 34 GB for
  # Q4_K_M with its vision projector) and reuses them after that. Putting 34 GB
  # in the Nix store would copy it on every change of hash and make garbage
  # collection a hazard. The first start takes as long as the download, so the
  # log is the place to watch: ~/Library/Logs/llama-server.log.
  #
  # Memory budget, on 64 GiB: Q4_K_M is the balance between quality and room
  # left over. It is an MoE with about 3B parameters active per token, so it is
  # fast even though all 33 GB must be resident. The GPU's wired limit is
  # capped at 40 GiB, below macOS's default of roughly 75% of RAM. That leaves
  # the model, a 256k context and its compute buffers enough room while
  # keeping about 24 GiB for macOS, apps and the 8 GiB Linux builder. If
  # loading ever fails for want of memory, raise the cap before shrinking the
  # context: Hermes refuses anything under 64,000 tokens.
  #
  # Hermes itself comes from Nous Research's flake through its Home Manager
  # module, which turns `settings` into ~/.hermes/config.yaml. That makes the
  # configuration Nix's: `hermes setup` and `hermes config set` are refused,
  # and changes are made here. The messaging gateway stays off until there is
  # a platform to connect it to; it needs tokens, which belong in an
  # environmentFiles entry outside this repository, never in `settings`.
  flake-file.inputs = {
    llama-cpp = {
      url = "github:ggml-org/llama.cpp/b13085";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Not following our nixpkgs: its Python environment is locked by uv2nix
    # against nixos-unstable, and 26.05 is older than that lock expects.
    # Pinned to a release, because main moves daily. See hermesPackage below
    # for the one thing the release needs patching on macOS.
    hermes-agent.url = "github:NousResearch/hermes-agent/v${hermesVersion}";
  };

  # The cap describes the machine, so the host includes it; the server and
  # Hermes are the user's. sysctl settings do not survive a reboot, but
  # activation runs at boot (org.nixos.activate-system), so the cap is
  # reapplied every time.
  features.gpu-wired-limit.darwin.system.activationScripts.postActivation.text = ''
    /usr/sbin/sysctl -w iogpu.wired_limit_mb=${toString (40 * 1024)} >/dev/null
  '';

  features.local-llm = let
    port = 8080;
    # 256k, shared by the server's four slots. Qwen4 is a hybrid model, so
    # most layers keep a fixed-size state and the cache grows slowly:
    # llama-fit-params put it at 6.5 GiB, 28 GiB on the GPU in all, against
    # 1.8 and 23 for 64k. At 64k, Hermes compacted a long chat at its 75%
    # mark, ~49k tokens, and spent minutes summarizing; now that waits for
    # ~196k. The cache is allocated in full at startup, not as chats grow.
    contextLength = 262144;
  in {
    homeManager = { pkgs, config, lib, ... }:
      let
        home = config.home.homeDirectory;
        system = pkgs.stdenv.hostPlatform.system;
        llama-cpp = inputs.llama-cpp.packages.${system}.default;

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
        # macOS hash itself, this override can go.
        pnpmDepsHashDarwin = "sha256-1vjeGjq9WRgVFvdCnkXhMfb5apuwP9tTDPlswMxtF+w=";
        hermesPackage = inputs.hermes-agent.packages.${system}.default.override (prev: {
          version = hermesVersion;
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

        # llama-cli, llama-bench and friends, for poking at the model by hand.
        home.packages = [ llama-cpp hermesApp ];

        # The desktop app runs its Hermes backend as a launchd job of its
        # own (com.nousresearch.hermes.runtime.<hash>) that outlives the
        # app, and a reopened app reconnects to it. After a rebuild that job
        # kept serving the previous Hermes until something stopped it: the
        # version fix went unnoticed for exactly that reason. So when the
        # package changes, stop every such job and let the app start a
        # fresh one. A chat mid-turn in the app is interrupted, which only
        # happens on an activation that changes Hermes. Settings count too:
        # the backend reads config.yaml once, so a new context length went
        # unseen by the app until its backend restarted.
        home.activation.restartHermesRuntime = let
          runtimeKey = builtins.hashString "sha256"
            (builtins.toJSON [ "${hermesPackage}" config.services.hermes-agent.settings ]);
        in lib.hm.dag.entryAfter [ "writeBoundary" ] ''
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
        '';

        launchd.agents.llama-server = {
          enable = true;
          config = {
            ProgramArguments = [
              "${llama-cpp}/bin/llama-server"
              "--hf-repo" "ggml-org/Qwen4-35B-A3B-GGUF:Q4_K_M"
              "--alias" "qwen4"
              "--host" "127.0.0.1"
              "--port" (toString port)
              "--ctx-size" (toString contextLength)
              "--n-gpu-layers" "999"
              "--flash-attn" "on"
              # Hermes's system prompt is 12–13k tokens, so the first message
              # of a session is mostly prompt processing. Larger micro-batches
              # than the default 512 keep the GPU busier while reading it.
              "--ubatch-size" "2048"
              # Saved state of chats not in a slot, so switching back to one
              # skips re-reading it. This is llama.cpp's default, kept on
              # purpose: a saved chat costs about 1.6 GiB per 64k tokens, so
              # less would not hold even one long chat at this context size.
              "--cache-ram" "8192"
              # The model's own chat template, which is what makes its tool
              # calls parse into OpenAI-style tool_calls for Hermes.
              "--jinja"
            ];
            RunAtLoad = true;
            KeepAlive = true;
            ThrottleInterval = 30;
            # Keep the model resident rather than let macOS treat the server
            # as background work and page it out.
            ProcessType = "Interactive";
            StandardOutPath = "${home}/Library/Logs/llama-server.log";
            StandardErrorPath = "${home}/Library/Logs/llama-server.log";
          };
        };

        # The desktop app shares ~/.hermes with the CLI, so it uses the same
        # model settings below. hermesApp above is what makes it clickable.
        programs.hermes-agent = {
          enable = true;
          desktop.enable = true;
        };

        services.hermes-agent = {
          enable = true;
          # programs.hermes-agent.package and the desktop app follow this.
          package = hermesPackage;
          settings.model = {
            provider = "custom";
            base_url = "http://127.0.0.1:${toString port}/v1";
            default = "qwen4";
            api_key = "local";
            context_length = contextLength;
          };
          # Hermes asks for "medium" by default, which Qwen4's chat template
          # rejects (it knows xhigh, high, low and off), so every session began
          # with a failed request and a retry. "high" is the template's default.
          settings.agent.reasoning_effort = "high";

          # Every enabled tool's schema rides in the system prompt, which a
          # cold session must read in full before it can answer. These three
          # cost about 2,300 of its ~12,000 tokens for little here:
          # sub-agents queue on the same single GPU, replies are read rather
          # than heard, and the terminal already runs scripts.
          settings.agent.disabled_toolsets = [ "delegation" "tts" "code_execution" ];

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
        };
      };
  };
}
