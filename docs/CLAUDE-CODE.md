# 🤖 Claude Code

Global instructions (`CLAUDE.md`), behaviour rules (`rules/`), hooks, settings and a custom
`statusline.sh`, all tracked in `~/.dotfiles/claude/` and symlinked into `~/.claude/` by `make link`.
Installing Claude Code and what lives outside this repo: [NEW-MACHINE.md](NEW-MACHINE.md), steps 4
and 5.

## The status line

`claude/statusline.sh` draws a boxed two-column status line: a project icon, the folder, git branch and
state, diff stats, the model with its context window and effort level, a context bar with its zone tag,
and the 5-hour usage bar with its reset countdown. The effort, zone and clock icons share a column, and
both bars grow to reach it when the model row is longer.

After the branch come, in grey, the commits to push `⇡` and to pull `⇣`, and the stash `$`. A merge,
cherry-pick, revert or rebase left halfway shows its name in orange.

The row below counts what changed, files on the left of the dotted line and lines on the right:

| Sign | Files | Colour |
|------|-------|--------|
| `=` | in conflict | red |
| `+` | staged | green |
| `!` | modified, not staged | orange |
| `✘` | deleted, not staged | red |
| `?` | untracked | blue |

The usage bar fills in thirds of a cell, and a purple line in it marks how much of the 5 hours has gone.
Colour past the line means the quota is going faster than the window.

`refreshInterval` in `settings.json` redraws it every 60 seconds, so the countdown and the purple line keep
moving while the session is idle.

The context bar measures tokens against the model's whole window:

| Zone | Tokens, on a 1M window |
|------|------------------------|
| fresh | under 200K |
| warm | 200K to 400K, the window Claude Code's `auto` auto-compaction is tuned to |
| heavy | 400K to 600K |
| `compact!` | 600K and beyond |

The colour of the bar follows the zone, green to red, and red starts at `compact!`.

`autoCompactWindow` is set to 1M in `settings.json`, so compacting is a manual call and
auto-compaction is only a safety net.

The project icon comes from marker files in the repo root (framework, language, runtime or build tool,
falling back to a folder icon). Frameworks and languages are also looked for one directory down, so a
Symfony app in `app/` beats a root `tsconfig.json`.

## Permissions

Read-only git/gh commands are allowed, and the usual writes (commit, push, rebase, clean, and changes
to PRs, issues, runs and repos) ask first. Auto mode decides the rest, `rm` and `git reset` included.

`make` and `git branch` are allowed too, except `git branch -D` and `-f`, which ask in every repo.
Inside this repo only, `.claude/settings.json` adds an `ask` for the `make` targets that install, link,
change the shell or touch the private repo, so the global `make` allow keeps working in other projects.

A prefix rule cannot tell a `gh api` read from a write, so `hooks/bash-guard.py` reads the whole command
and asks only for a method, body or GraphQL mutation that can write, with what it writes and where in
the question. If the hook itself fails it asks rather than letting the command through.

## Connectors

Claude Code picks up the claude.ai connectors of the signed-in account, so they are set up there and
not in this repo. `claude/settings.json` denies every Slack and Gmail tool that speaks in your name
(Slack messages, drafts, reactions, canvases, lists and their comments, new channels and file uploads,
Gmail sends, replies and forwards), and leaves reading them allowed. Google Calendar is read-only too:
creating, changing, deleting and answering events are denied. The same list blocks the Linear tools
that merge or approve a pull request, the one that posts comments (it signs them "via MCP"), and every
one that deletes (`Delete*`).

Two limits of that list:

- The deny names the connector's tools, `mcp__claude_ai_<Service>__…`: a Slack plugin would expose the
  same actions under other names, which this list does not cover.
- A connector can rename its tools (Linear did in December 2026), and a deny with an old name blocks
  nothing without any warning.

## Defaults

Auto mode, effort saved per model (`modelSettings`), Spanish responses, voice dictation, fullscreen TUI,
and no AI attribution in commits/PRs, session link trailer included.

The automatic session recap is off (`awaySummaryEnabled`), because it is generated outside the hook
pipeline and reaches the screen unprocessed. `/recap` still produces one on demand.

## Rules

- `rules/narrow-tables.md` keeps tables narrow enough to read without scrolling sideways. In
  fullscreen, Claude Code scrolls a wide table in a reply, but in the plan approval dialog it still
  turns the table into a list when one cell needs more than 4 lines.
- `rules/pr-bodies.md` holds everything about pull requests: the language of the title and the body,
  and the look of the body (a summary box on top, a red one when it must not be merged, an emoji per
  section, screenshots of visible changes, coloured Mermaid diagrams and real output before prose).
- `rules/slack-and-clipboard.md` covers messages to paste into Slack, copied with `slack-clip`, and
  which command copies any other text: `slack-clip` or `pbcopy`, by whether the place reads markdown.

Library questions go to the Context7 MCP server. It has no rule here, because it sends Claude its own
instructions. It has to be added by hand: see [NEW-MACHINE.md](NEW-MACHINE.md), step 5.
