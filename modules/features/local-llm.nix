{ inputs, ... }: {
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
  # the model, a 64k context and its compute buffers enough room while keeping
  # about 24 GiB for macOS, apps and the 8 GiB Linux builder. If loading ever
  # fails for want of memory, raise the cap before shrinking the context:
  # Hermes refuses anything under 64,000 tokens.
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
    # Pinned to a release: main's lock carried a stale pnpm hash for the TUI
    # (2026-12-08), which the docs' "may break at any point" warns about.
    hermes-agent.url = "github:NousResearch/hermes-agent/v2026.9.24";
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
    contextLength = 65536;
  in {
    homeManager = { pkgs, config, ... }:
      let
        home = config.home.homeDirectory;
        llama-cpp = inputs.llama-cpp.packages.${pkgs.stdenv.hostPlatform.system}.default;
      in
      {
        imports = [ inputs.hermes-agent.homeManagerModules.default ];

        # llama-cli, llama-bench and friends, for poking at the model by hand.
        home.packages = [ llama-cpp ];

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
        # model settings below. On macOS the module installs only the
        # `hermes-desktop` command, with no .app bundle.
        programs.hermes-agent = {
          enable = true;
          desktop.enable = true;
        };

        services.hermes-agent = {
          enable = true;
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
