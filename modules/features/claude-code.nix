{
  # Claude Code.
  #
  # The binary comes from the Homebrew cask rather than nixpkgs, whose 26.05
  # release trails upstream; activation's `upgrade` keeps the cask current.
  # home-manager owns only the configuration worth version controlling.
  #
  # `context` installs ./claude-code.md as ~/.claude/CLAUDE.md — the
  # preferences Claude carries into every project. It lands as a read-only
  # symlink into the Nix store, so changing a preference means editing that
  # file and activating, not editing in place. Asking Claude to remember
  # something across projects is therefore a commit here.
  #
  # Deliberately not declared: `settings`, because writing it would make
  # ~/.claude/settings.json a read-only symlink and Claude Code writes that
  # file itself whenever you change theme, model or effort through /config.
  # Everything else under ~/.claude is session state, not configuration —
  # docs/claude-code.md has the full inventory.
  features.claude-code = {
    darwin.homebrew.casks = [ "claude-code" ];

    homeManager.programs.claude-code = {
      enable = true;

      # The cask provides the binary; home-manager would otherwise install a
      # second copy from nixpkgs.
      package = null;

      context = ./claude-code.md;
    };
  };
}
