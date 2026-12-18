---
name: nix-config
description: Add, remove or change apps and settings on Jacob's machines through the /etc/nix-darwin flake, end to end. Use for requests like "add blender to my laptop", "remove godot from my mac", "turn on X on the studio".
---

# Changing Jacob's machines through the flake

Every Mac Jacob owns is configured by the Den flake at `/etc/nix-darwin`
(GitHub: `jacobranson/nix-config`). A request to install, remove or change
something on a machine means a change to that repo, carried through to the
live machine. Jacob wants it to happen in one go: he asks, it is done, he gets
one line back. Don't stop to ask unless a rule below says to.

## Before anything

Read `/etc/nix-darwin/CLAUDE.md`, which covers the repo's rules and preferences
and links to `docs/layout.md` and `docs/workflows.md`. Don't rediscover what
they already say.

## Which machine

Hosts are listed in `modules/hosts.nix`, and each one's includes are in
`modules/hosts/<host>.nix`.

- "my Mac", "the Studio": `mac-studio`.
- "this computer", "here": when you are reached through the Hermes desktop app
  on another computer, the "User's computer" block in your prompt names it.
  Match its hostname to a host.
- Any other name ("my laptop", "the Air"): match it to a host by name. If
  nothing matches, or two hosts could, ask which one. That's the only reason to
  ask here.

Edits are always made in the Studio's checkout. Another machine's
`/etc/nix-darwin` is only ever fast-forwarded by `just -g rebuild`, never
edited.

## Ask first, and only for these

- Removing an app or package. `cleanup = "zap"` deletes the app's data along
  with it.
- Updating flake inputs (`nix flake update`).
- Anything touching security, `sudo`, SSH or secrets.

Everything else goes ahead without asking.

## Procedure

1. **Start clean.** In `/etc/nix-darwin`, `git status --short --branch` must
   show a clean `main`. Then run `git pull --ff-only`. If the tree is dirty, or
   a `nix-config/*` branch or worktree from earlier work exists, stop and say
   so. Another change is in flight.
2. **Check whether it's already there.** Search `modules/` for the app or
   package. If it's already a feature, maybe it only needs including on another
   host, or it's already done. Say which.
3. **Look it up.**
   - On macOS, prefer a Homebrew cask for GUI apps
     (`brew info --cask <name>`). Use nixpkgs only when there is no cask, or
     for command-line tools.
   - For the Linux side, find the nixpkgs attribute with
     `nix eval nixpkgs#<attr>.meta.description`. Note whether it's unfree.
4. **Work in a worktree:**
   `git worktree add -b nix-config/<slug> /tmp/nix-config-<slug> main`.
5. **Write it platform-neutral.** One feature, `modules/features/<name>.nix`,
   with a `darwin` part and a `nixos` part, so a Linux host can opt in later.
   For an app:

   ```nix
   {
     # One line on why, if there is a why (e.g. why a cask, why not the
     # nixpkgs build).
     features.blender = {
       darwin.homebrew.casks = [ "blender" ];
       nixos = { pkgs, ... }: { environment.systemPackages = [ pkgs.blender ]; };
     };
   }
   ```

   - Use `os` only for something both platforms take in the same form.
   - Leave out the `nixos` part if no Linux build exists, and say so in a
     comment.
   - Include the feature from `modules/hosts/<host>.nix` for apps on a machine.
     Include it from `modules/users/jacobranson.nix` only when it grants the
     user something on every machine.
   - `git add` new files: Nix can't see untracked ones.
   - If the change needs a new flake input, declare it in the module's
     `flake-file.inputs`, then run `nix run .#write-flake`. Never edit
     `flake.nix` by hand.
6. **Validate in the worktree.**
   - Evaluate every host:
     `nix eval --raw .#darwinConfigurations.<host>.config.system.build.toplevel.drvPath`
     for each one, and the same under `nixosConfigurations` for any Linux
     host.
   - Build each host you changed: `nix build --no-link .#darwinConfigurations.<host>.system`.
     The Studio builds for any Apple Silicon Mac.
   - Any new `den:` warning counts as a failure. Fix it, or abandon the change
     and report.
7. **One commit.** Squash with `git reset --soft main` if there are several,
   then commit with a short imperative subject and one line on why, for
   example: `Add Blender to the Air` / `Cask over nixpkgs: the cask is
   Blender's own signed build.`
8. **Land it.** In `/etc/nix-darwin`:
   - `git merge --ff-only nix-config/<slug>`
   - `git push origin main`
   - `git worktree remove /tmp/nix-config-<slug>`
   - `git branch -d nix-config/<slug>`
9. **Apply it.** Run `just -g rebuild` on each machine the change is for. It
   fast-forwards that machine's checkout to `origin/main`, activates
   detached, and waits.
   - On the Studio, run it in your own terminal.
   - On another Mac, use `terminal(command="just -g rebuild", device="user")` through
     the desktop app.
   - If that Mac isn't connected, don't wait for it. The nightly rebuild at
     03:00 picks the change up. Say so in the report.
10. **Confirm it landed.** The app is in `/Applications`, the command
    resolves in a fresh shell, or the service is loaded. Check on the machine
    it's for.
11. **Report in one line.** Say what changed, on which machine, and the
    commit. Add anything Jacob must do himself, like a sign-in, a macOS
    permission prompt, or "the Air will get it tonight".

## If something fails

- **Before step 8:** nothing has landed. Remove the worktree and branch, and
  report what failed with the relevant lines of output.
- **Activation fails after pushing:** `git revert --no-edit HEAD`, push, and
  `just -g rebuild` again, so `main` never points at a broken configuration. Then
  report with the tail of `~/Library/Logs/rebuild.log`.

## When the change is to Hermes itself

When the change touches Hermes' settings or its package, activation restarts
Hermes' backend. If you are Hermes, that ends your own turn. So finish steps
1–8 first, tell Jacob the change is pushed and being applied and that this
reply may be cut off, and only then run `just -g rebuild`. It runs in its own session,
so it completes either way.

The restart also cuts every live connection to the gateway for ~10–30
seconds — including Jacob's, if he is on the app or hermes.rooster.rocks
away from the machine. The path self-heals (the Pangolin connector only
logs `connection refused` while the target is down and resumes after), so
before running the rebuild tell him: connections drop for about half a
minute, reopen the app afterwards. The dangerous case is a FAILED
activation leaving the backend down: mac-studio has no SSH, so there is
no remote way in — flag that risk, or let the nightly 03:00 rebuild apply
non-urgent changes instead.

The restart kills the rebuild process too: a background `just -g rebuild` can
report exit -15 / `killed` (SIGTERM via `gateway_shutdown`) even though the
activation finished successfully. Never treat that status as a failure and
never re-run the rebuild on account of it. Verify instead: the tail of
`~/Library/Logs/rebuild.log` should show the activation steps completing
(last one `setupLaunchAgents`), and the service's own log should show it
restarted with the new state (e.g. `~/.hermes/logs/gateway.log`).
