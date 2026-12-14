{
  # Homebrew renamed the balenaetcher cask to etcher in December 2026.
  # Installs made under the old name need `brew migrate --cask balenaetcher`
  # once, or zap cleanup sees the old name as unlisted.
  features.balena-etcher = {
    darwin.homebrew.casks = [ "etcher" ];
  };
}
