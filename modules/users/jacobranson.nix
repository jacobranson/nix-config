{ __findFile, ... }: {
  den.aspects.jacobranson = {
    homeManager.programs.git.settings.user = {
      name = "Jacob Ranson";
      email = "code@jacobranson.dev";
    };

    includes = [
      <den/primary-user>
      # (<den/user-shell> "zsh") TODO https://github.com/denful/den/discussions/618

      <features/starship>
      <features/helix>
      <features/git>
      <features/github>
      <features/docker>
      <features/forgejo-runner>
      <features/openssh>
      <features/passwordless-rebuild>
      <features/claude-code>
      <features/cloudron>
      <features/wakeonlan>
      <features/lg-tv>
      <features/hermes>
      <features/pangolin-site>
      <features/just>
    ];
  };
}
