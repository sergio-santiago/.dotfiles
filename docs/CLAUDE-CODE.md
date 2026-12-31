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

The row below counts what changed, files first and the lines added and removed in parentheses:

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

After the model name, a person talking says whether the [spoken replies](#spoken-replies) are on in this
session, in pink, or off, crossed out in grey. In that row a dot joins two that go together, the model and
its voice, the window and the effort, and a dotted line splits the two pairs.

The project icon comes from marker files in the repo root (framework, language, runtime or build tool,
falling back to a folder icon). Frameworks and languages are also looked for one directory down, so a
Symfony app in `app/` beats a root `tsconfig.json`.

## Permissions

Three layers, and each one does a single job:

| Layer | Decides | Where |
|-------|---------|-------|
| `deny` | what Claude never does: write in Slack, Gmail, Calendar or Linear comments | `settings.json` |
| `bash-guard.py` | what always asks, with a card | `hooks/` |
| auto mode | everything else, `rm` and `git reset` included | Claude Code |

There is no `ask` rule for git or gh. A rule matches how a command starts, so `git -C <dir> push` got past
it, and its text took the place of the reason on screen. The `allow` list only has web reads, since auto mode
reviews the rest anyway.

### The cards

A hook can write the text on top of the question, so each action says what it achieves before the command:

```
   █▀▄▀█ █▀▀ █▀█ █▀▀ █▀▀                                       🛑 CRÍTICO
   █ ▀ █ ██▄ █▀▄ █▄█ ██▄                                     PR #12 · web

   ●━━━━━━━━━━━━━━━━━━━━━━●━━━━━━━━━━━━━━━━━━━━━ 🔀 ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄○
   local                rama                   MASTER          producción


   The chat shows every report, with a link to its conversation.

   👀  Nadie la ha aprobado
   ✅  La CI está bien

   3 archivos  ·  feature/reports
```

The order is always the same: the title, the route with the emoji where the action arrives, what it achieves,
what could make you say no, and where. Only a critical action has big letters.

| Reach | Meaning | Actions |
|-------|---------|---------|
| 🛑 CRÍTICO | main, production or hard to undo. Big letters | merge, deploy and workflow runs, release, push to main, delete a remote branch or a repo, close a PR |
| 🔶 REMOTO | it reaches GitHub | open, edit or mark a PR as ready, comments, reviews, issues, push to a branch, cancel or rerun the CI |
| 🔹 LOCAL | it stays on this computer | commit, rebase, `git branch -D` and `-f`, `git clean` |

| Card | What it puts first |
|------|--------------------|
| commit | the whole message |
| push | the commits, its PR, and whether a forced one drops commits of somebody else |
| merge, ready | the summary of the PR (its box on top, or its first paragraph), conflicts, reviews and CI |
| deploy | what has been merged since the last deploy to that environment |
| open or edit a PR | the title and the summary, or the sections that change |
| comment, reply | the comment it answers, and the whole text |
| delete a branch, rebase | the commits that would be lost, or that move |
| the rest | what Claude wrote about the command, marked as `Según Claude`, since nobody has checked it |

A `gh api` call that writes gets the card of what it does, and a read goes through. A card holds 22 rows, so its
title stays on screen. Only the text is ever cut, and the card says how many lines are missing. The commits of
other people come from the last fetch, not from GitHub.

A listed action mixed with other steps, or with its target in a variable, never reaches the question. The
hook sends it back to Claude, which sends it again alone. That is also what keeps the hook small: it does not
try to understand odd commands, so an odd command is not a reason to add a pattern.

Local actions are free in temporary folders and in a repository with `git config claude.askLocal false`. A
push to a folder of this computer is free too.

Limits: `Yes` is still the option selected, and an action inside a script file is not seen. Claude Code's own
check for dangerous removals also asks, and no hook can answer it.

### Checking how it goes

`scripts/permission-audit.py` reads the session records and says how many questions there were, about what,
and how fast they were answered. `--since` sets the first day, and `--replay` passes every recorded command
through the current hook. The records last about 30 days.

Inside this repo only, `.claude/settings.json` adds an `ask` for the `make` targets that install, link,
change the shell or touch the private repo.

## Spoken replies

Dictating a prompt is quick and reading the answer is not. With the voice on, a session says out loud
what it has done and what it needs, while the code and the tables stay on screen. Off by default on a new
machine.

| Command | Where | Effect |
|---------|-------|--------|
| `speak claude on`, `speak claude off` | a terminal | how the sessions opened from now on start. The open ones stay as they are |
| the same with `--all` | a terminal | that, and the open ones too |
| `/speak on`, `/speak off` | inside Claude Code | only that session. `/speak` alone changes it. The hook answers, so it costs no turn |
| `speak stop` | anywhere | cuts what is being said, and nothing else changes |

A session keeps its choice after a `/clear`, and a new one in the same tab starts from the default again.
The status line always shows it after the model: 󰗋 in pink when the session talks, 󰻔 in grey when it
does not.

What is heard is not the reply. `hooks/speak-replies.py` asks Claude to end each one with a short
paragraph written for the ear, a quote marked with 🔊, and reads that one. A question with options is read too,
since it waits for an answer in the middle of a turn.

- **It never talks over an open microphone.** It stops the moment one opens, in any tab or app, and
  waits for it to close before starting. So it is quiet while you dictate and during a call. After three
  minutes of waiting, it gives up.
- **Sessions take turns.** Two that finish together are heard one after the other, and each says its
  project when it is not the one heard last.
- **A new prompt silences its own session**, not the others, and so does answering a question it was
  reading. Typing alone does not: `/speak stop` is the way to cut it without sending anything.
- `claude -p` and subagents never talk.

The voice and the command are in [VOICE.md](VOICE.md).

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
- `rules/audio.md` sends any audio made from text to `speak`, with how to split it for a page, and
  recordings to `transcribe`. It names the licence limit of the voice.
- `rules/slack-and-clipboard.md` covers messages to paste into Slack, copied with `slack-clip`, and
  which command copies any other text: `slack-clip` or `pbcopy`, by whether the place reads markdown.

Library questions go to the Context7 MCP server. It has no rule here, because it sends Claude its own
instructions. It has to be added by hand: see [NEW-MACHINE.md](NEW-MACHINE.md), step 5.
