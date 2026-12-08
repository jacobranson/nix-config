{ inputs, ... }: {
  flake-file.inputs = {
    nix-homebrew = {
      url = "github:zhaofengli/nix-homebrew";
      inputs.brew-src.follows = "brew-src";
    };
    # nix-homebrew pins brew to an older tag than homebrew-core's formulae
    # expect, so track a release that understands the current formula DSL.
    brew-src = {
      url = "github:Homebrew/brew/7.0.20";
      flake = false;
    };
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
  };
  
  features.homebrew = {
    darwin = { config, ... }: {
      imports = [
        inputs.nix-homebrew.darwinModules.nix-homebrew
      ];

      environment.variables.HOMEBREW_NO_ANALYTICS = "1";

      nix-homebrew = {
        enable = true;
        mutableTaps = false;
        user = config.system.primaryUser;
        taps = {
          "homebrew/homebrew-core" = inputs.homebrew-core;
          "homebrew/homebrew-cask" = inputs.homebrew-cask;
        };
      };

      homebrew = {
        enable = true;
        enableZshIntegration = true;
        taps = builtins.attrNames config.nix-homebrew.taps;

        onActivation = {
          autoUpdate = true;
          cleanup = "zap";
          upgrade = true;
        };
      };
    };
  };
}
