# Claude Code: what is configuration and what is state

`~/.claude` mixes three different kinds of thing: a little configuration, a
lot of session state, and a cache of content synced down from claude.ai. Only
the first belongs in version control, and only part of that can be a read-only
symlink without breaking the tool.

## Owned by this repo

| Path | Becomes |
| --- | --- |
| `modules/features/claude-code.md` | `~/.claude/CLAUDE.md` — preferences carried into every project, installed as a read-only symlink into the Nix store. |
| `CLAUDE.md` | Nothing; it is read in place whenever Claude works in `/etc/nix-darwin`. |
| `docs/*.md` | Nothing; referenced from `CLAUDE.md` for anything that needs more than a line. |

Because the user file is a store symlink, changing a cross-project preference
is an edit to `modules/features/claude-code.md` plus an activation. Asking
Claude to "remember" something globally is a commit here, not an in-place
append — that is the trade for having it version controlled.

The old hand-maintained copy was moved to `~/.claude/CLAUDE.md.pre-nix` when
home-manager took over the path; it is safe to delete once you are happy.

## Left mutable on purpose

`~/.claude/settings.json` holds `effortLevel`, `theme`, `switchModelsOnFlag`
and `remoteControlAtStartup` — all of which Claude Code rewrites when you
change them through `/config`. `programs.claude-code.settings` would turn that
file into a read-only symlink and break those writes, so it is deliberately
not declared. Same reasoning for everything in the next section.

Settings are layered, and only the middle one would ever belong in a repo:

- `~/.claude/settings.json` — yours, machine-wide, mutable.
- `<repo>/.claude/settings.json` — per-project, intended to be committed. Not
  used here yet; it is where project-scoped permissions or hooks would go, and
  it is plain version control with no Nix involved.
- `<repo>/.claude/settings.local.json` — per-project, machine-local, should
  stay out of git.

## Session state — never version control, never symlink

Observed sizes are from October 2026 and will drift.

| Path | What it is | Size |
| --- | --- | --- |
| `~/.claude/projects/<slug>/*.jsonl` | Full transcript of every session, one file per session, keyed by working directory | 2.9 GB |
| `~/.claude/file-history/<uuid>/` | Per-session snapshots of files that were edited (backs edit history) | 158 MB |
| `~/.claude/plugins/` | Marketplace metadata and plugins synced from claude.ai | 17 MB |
| `~/.claude/skills/synced/` | Skills synced from claude.ai | 4.3 MB |
| `~/.claude/cache/` | Changelog, model catalog, issue cache | 1 MB |
| `~/.claude/sessions/`, `session-env/`, `shell-snapshots/`, `ide/`, `state/`, `backups/` | Live session bookkeeping: keys, per-session environment, captured shell state, IDE lock files | small |
| `~/.claude/history.jsonl` | Your prompt history (`display`, `project`, `sessionId`, `timestamp`) | small |
| `~/.claude.json` | Machine-level account and UI state: `oauthAccount`, `machineID`, onboarding flags, feature caches, and a `projects` map of per-directory history | 64 KB |

Deleting a project's transcripts is safe but costs you `--resume` and
`--continue` for those sessions. `~/.claude/.last-cleanup` records when Claude
Code last pruned on its own.

## Memory

Claude keeps per-project memory in
`~/.claude/projects/<slug>/memory/`, as one file per fact plus a `MEMORY.md`
index. For this repo that directory does not exist yet — nothing has been
written.

It is deliberately not managed from here. Memory files are written by the
agent at runtime, so a read-only store symlink would break the mechanism
outright. If you want that history under version control, make the memory
directory its own small git repository rather than routing it through Nix;
that keeps writes working while still giving you diffs.

## Project skills

`.claude/skills/nix-config/` is the workflow for changing a machine through
this repo, from request to activation. It is a plain file under version
control, read in place by Claude Code as a project skill and by Hermes, whose
`skills.external_dirs` points at this directory (`modules/features/hermes.nix`).
One copy, so the procedure cannot drift between the two agents.

`.claude/agents/` and `.claude/commands/` are still unused.
