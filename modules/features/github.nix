{
  features.github = {
    homeManager.programs.gh = {
      enable = true;

      settings = {
        # Clones and remotes use SSH, so GitHub is reached with the same FIDO2
        # credential as everything else rather than with a stored token. The
        # cost is a PIN and a touch per push; change this to "https" to trade
        # that for the token below.
        git_protocol = "ssh";
      };

      # Stated rather than left to the default, because it changes how `git`
      # itself authenticates: gh becomes the credential helper for github.com
      # and gist.github.com only. Nothing else, and in particular nothing on
      # forge.waxwing.studio, is affected.
      gitCredentialHelper = {
        enable = true;
        hosts = [
          "https://github.com"
          "https://gist.github.com"
        ];
      };
    };
  };
}
