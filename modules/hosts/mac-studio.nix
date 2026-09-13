{ __findFile, ... }: {
  den.aspects.mac-studio = {
    includes = [
      <features/homebrew>
      <features/fastfetch>
      <features/ghostty>
      <features/vscode>
      <features/godot>
      <features/balena-etcher>
      <features/passwordless-rebuild>
      <features/linux-builder>
    ];
  };
}
