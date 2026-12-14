{
  # No nixos part: nixpkgs has no Fluxer package yet, so only the cask exists.
  features.fluxer = {
    darwin.homebrew.casks = [ "fluxer" ];
  };
}
