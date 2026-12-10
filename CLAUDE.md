# Working in this repository

A [Den](https://github.com/denful/den) flake that configures one Mac
(`mac-studio`) through nix-darwin and home-manager. It lives at
`/etc/nix-darwin`, which is the default flake directory for both
`darwin-rebuild` and `nh` on macOS, so most commands need no path argument.

## Before editing

- **`flake.nix` is generated.** Declare an input in the module that needs it,
  under `flake-file.inputs`, then run `nix run .#write-flake` to regenerate.
  Never hand-edit `flake.nix` — the header says as much.
- **Every `.nix` file under `modules/` is imported automatically** by
  `import-tree`; there is no import list to update. Other file types are
  ignored, which is why `modules/features/claude-code.md` can sit beside its
  module. A new file must be `git add`ed before Nix can see it at all.
- **A module only declares an aspect.** Nothing takes effect until a host or a
  user `includes` it. See `docs/layout.md`.

## Rebuilding

```bash
sudo darwin-rebuild switch --flake .   # passwordless; safe to run unattended
nh darwin switch .                     # same, plus a package diff
```

Both activate without a password by design, so a change can be finished
without stopping to ask for input. For anything unattended, detach it — a
pending Ghostty or VS Code cask upgrade will quit the terminal you are running
in and take activation down with it:

```bash
nohup sudo darwin-rebuild switch --flake . > /tmp/switch.log 2>&1 &
tail -f /tmp/switch.log
```

`docs/workflows.md` covers that, the scope of the passwordless grant, where
activations are logged, and how to roll back.

## Conventions

- **Comments explain why, not what.** Most modules here open with a paragraph
  on the reasoning or the trade-off being made; match that. A sentence of
  history ("nix-homebrew pins the 7.0.4 tag, which cannot parse …") is worth
  more than a restatement of the code.
- **Scope deliberately.** `os` for what both platforms share, `darwin`/`nixos`
  for platform specifics, `homeManager` for the user environment. Include a
  feature from a user aspect when it grants that user something, and from a
  host aspect when it describes the machine.
- **Commits**: short imperative subject, a wrapped body explaining the
  reasoning rather than the diff, trailers at the end. `git log` is the
  reference.
- **Apps: casks first, platform-neutral always.** On macOS a GUI app comes
  from a Homebrew cask when one exists, nixpkgs otherwise. A feature carries a
  `nixos` counterpart from nixpkgs whenever there is a Linux build, so any
  host can opt in, even when the request was for one Mac.
- **Changing a machine end to end** — worktree, validation, one commit, push,
  `just -g rebuild` on the machine it is for — is `.claude/skills/nix-config/SKILL.md`.
  Hermes reads the same file.
- **Leave mutable Claude Code state alone.** `docs/claude-code.md` lists what
  belongs in this repo and what is machine state that must stay writable.
