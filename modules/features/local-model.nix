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
  # the model, a 256k context and its compute buffers enough room while
  # keeping about 24 GiB for macOS, apps and the 8 GiB Linux builder. If
  # loading ever fails for want of memory, raise the cap before shrinking the
  # context: Hermes refuses anything under 64,000 tokens.
  #
  # This is the half of the local setup that belongs to one machine: the
  # weights, the server and the GPU cap need a Mac with the memory for them,
  # so mac-studio includes it. features.hermes is the half every Mac gets.
  # Included alongside it, this points Hermes at the server; elsewhere Hermes
  # has no model of its own and is meant to connect to this machine's agent
  # from the desktop app (Settings → Machines).
  flake-file.inputs.llama-cpp = {
    url = "github:ggml-org/llama.cpp/b13085";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  features.local-model = let
    port = 8080;
    # 256k, shared by the server's four slots. Qwen4 is a hybrid model, so
    # most layers keep a fixed-size state and the cache grows slowly:
    # llama-fit-params put it at 6.5 GiB, 28 GiB on the GPU in all, against
    # 1.8 and 23 for 64k. At 64k, Hermes compacted a long chat at its 75%
    # mark, ~49k tokens, and spent minutes summarizing; now that waits for
    # ~196k. The cache is allocated in full at startup, not as chats grow.
    contextLength = 262144;
  in {
    # sysctl settings do not survive a reboot, but activation runs at boot
    # (org.nixos.activate-system), so the cap is reapplied every time.
    darwin.system.activationScripts.postActivation.text = ''
      /usr/sbin/sysctl -w iogpu.wired_limit_mb=${toString (40 * 1024)} >/dev/null
    '';

    # Included from the host, an aspect's homeManager key is dropped, and
    # without a warning: host scope has no home to put it in. to-users is
    # Den's edge from a host to the homes of its users.
    provides.to-users.homeManager = { pkgs, config, ... }:
      let
        home = config.home.homeDirectory;
        llama-cpp = inputs.llama-cpp.packages.${pkgs.stdenv.hostPlatform.system}.default;
      in
      {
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

        services.hermes-agent = {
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
        };
      };
  };
}
