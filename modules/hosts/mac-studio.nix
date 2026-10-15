{ __findFile, ... }: {
  den.aspects.mac-studio = {
    includes = [
      <features/homebrew>
      <features/fastfetch>
      <features/ghostty>
      <features/vscode>
      <features/claude-code>
      <features/godot>
      <features/balena-etcher>
      <features/vorssaint>
      <features/openlogi>
      <features/passwordless-rebuild>
      <features/linux-builder>
    ];
  };
}
