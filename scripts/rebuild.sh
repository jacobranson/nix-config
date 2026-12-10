#!/usr/bin/env bash
# Fast-forward /etc/nix-darwin to origin/main and activate it, if that is not
# already what is live. Installed by modules/features/rebuild.nix, which
# builds this file into the store with its tools pinned and shellchecks it;
# run it as `just -g rebuild`. Running it straight from the checkout works
# for testing (git, jq and python3 need to be on PATH).
#
# Everything is inside main(), called on the file's last line together with
# exit, so bash has read all it will ever run before the git merge below can
# replace this very file. Bash otherwise reads a script as it goes, and a run
# from the checkout could execute half of the old version and half of the new.
set -euo pipefail

repo=/etc/nix-darwin
log="$HOME/Library/Logs/rebuild.log"

usage() {
  echo "usage: just -g rebuild [--force]"
  echo "  Fast-forward $repo to origin/main and activate it if that is"
  echo "  not what is live. --force activates even when it is."
}

die() {
  echo "rebuild: $1" >&2
  exit 1
}

main() {
  local force=0
  for arg in "$@"; do
    case "$arg" in
      --force) force=1 ;;
      -h | --help) usage; exit 0 ;;
      *) usage >&2; exit 2 ;;
    esac
  done

  # A second machine's checkout only ever moves forward to origin/main.
  # Local edits or a diverged branch there are a mistake to look at, not to
  # merge over.
  cd "$repo"
  [ "$(git symbolic-ref --quiet --short HEAD)" = main ] \
    || die "$repo is not on main; leaving it alone"
  [ -z "$(git status --porcelain)" ] \
    || die "$repo has uncommitted changes; leaving it alone"

  git fetch --quiet origin main
  git merge --quiet --ff-only origin/main \
    || die "main and origin/main have diverged; resolve that by hand"

  # Activating upgrades casks, and an upgrading cask quits its app, so a run
  # with nothing new to apply (most nights) does nothing at all.
  local head live
  head="$(git rev-parse HEAD)"
  live="$(jq -r '.configurationRevision // empty' /run/current-system/darwin-version.json)"
  if [ "$head" = "$live" ] && [ "$force" = 0 ]; then
    echo "rebuild: up to date at ${head:0:7}"
    exit 0
  fi

  # Activation runs in a session of its own. A cask upgrade can quit the
  # terminal this was started from, and a change to Hermes stops Hermes'
  # backend job, whose whole process group launchd then kills. Under nohup
  # alone the activation would still be in that group; setsid takes it out.
  local status pid code
  status="$(mktemp "${TMPDIR:-/tmp}/rebuild-status.XXXXXX")"
  echo "rebuild: activating ${head:0:7}; log: $log"
  # The inner script's $1 and $2 are its own arguments, expanded there.
  # shellcheck disable=SC2016
  python3 -c 'import os, sys; os.setsid(); os.execv(sys.argv[1], sys.argv[1:])' \
    /bin/sh -c '/usr/bin/sudo -n /run/current-system/sw/bin/darwin-rebuild switch --flake "$1"; echo "$?" > "$2"' \
    sh "$repo" "$status" > "$log" 2>&1 < /dev/null &
  pid=$!

  # Waiting is only for whoever asked. If this process is killed, the
  # activation carries on and the log still says how it went.
  while kill -0 "$pid" 2>/dev/null; do sleep 2; done
  code="$(cat "$status" 2>/dev/null || echo 1)"
  rm -f "$status"
  if [ "$code" = 0 ]; then
    echo "rebuild: activated ${head:0:7}"
  else
    tail -n 20 "$log" >&2
    die "activation failed (exit $code); see $log"
  fi
}

main "$@"; exit
