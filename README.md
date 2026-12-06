# My dotfiles
* Managed by GNU stow
* MacOS setup
* Terminal-Based Personal Development Environment
* Keyboard Centric
* Minimal

## Claude skills

Skills are Claude Code plugins, never symlinks. Every marketplace and plugin is declared in `claude/.claude/settings.json`, shared by all machines:

| Tier | Marketplace repo | Plugins |
|---|---|---|
| Public, generic | [hrsather/ai-skills](https://github.com/hrsather/ai-skills) | `sdlc` (ship workflow + hooks) |
| Private, personal and side businesses | hrsather/personal-skills | `life` |
| Work | the work skills repo (to be added) | work plugins |

A machine that can't reach a marketplace (e.g. the personal machine and the work repo) skips it and starts normally (tested with a nonexistent GitHub marketplace), so one settings file serves every machine.

Skills inside plugins answer to their bare names (`ship`) as well as `sdlc:ship`. Leave `version` out of `plugin.json` so every pushed commit counts as an update.

Add a marketplace or plugin by editing `settings.json` and committing it, or with the CLI (which writes to the same stowed file, so commit the result):

```
claude plugin marketplace add <owner>/<repo>
claude plugin install <plugin>@<marketplace>
```

A marketplace repo has `.claude-plugin/marketplace.json` and `plugins/<name>/` with `.claude-plugin/plugin.json`, `skills/<skill>/SKILL.md`, and optionally `hooks/hooks.json` (see ai-skills). Test local edits with `claude --plugin-dir <repo>/plugins/<name>`, then push and run `claude plugin marketplace update <marketplace>`.

Repo-specific skills live in that repo's `.claude/skills/` (e.g. homelab's cluster skills).

## Agent instructions and pi

Global rules live in `claude/.claude/global-rules.md`, shared by Claude Code and [pi](https://pi.dev). `claude/.claude/CLAUDE.md` imports it with `@global-rules.md` and adds the Claude-only work import. `pi/.pi/agent/AGENTS.md` symlinks to the same file. It isn't named `AGENTS.md` in `~/.claude/` because Claude Code also loads `.claude/AGENTS.md` from parent directories, which would load the rules twice in repos under `~`.

pi loads skills from marketplace repos as pi packages, listed under `packages` in `pi/.pi/agent/settings.json`. A repo becomes one by adding a `package.json` with a `pi.skills` path (see ai-skills). `auth.json`, `sessions/` and `models-store.json` in `~/.pi/agent/` stay local and untracked.

## forge

forge (private, hrsather/forge) runs Linear issues as Claude sessions in Rex. Its config lives in the private repo hrsather/forge-pipelines, so private details stay out of this public repo; `update.sh` replaces the old `~/.config/forge` link into `~/Repos/forge/config` with a real folder and, if `~/.config/forge/config.toml` doesn't exist, writes it holding only `pipelines_repo = "hrsather/forge-pipelines"` (machine-only overrides go in that file, which `update.sh` never overwrites), installs forge from `~/Repos/forge` with `uv tool install` and runs `forge install` to load its launchd agent. Secrets (Linear and GitHub App credentials, and the owner's Linear email) live in the Keychain under account `forge`, never in this repo.
