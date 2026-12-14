{ __findFile, ... }: {
  den.aspects.mac-studio = {
    includes = [
      <features/homebrew>
      <features/fastfetch>
      <features/ghostty>
      <features/vscode>
      <features/godot>
      <features/balena-etcher>
      <features/fluxer>
      <features/vorssaint>
      <features/openlogi>
      <features/linux-builder>
      <features/local-model>
      <features/rebuild>
    ];
  };
}
