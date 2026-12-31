# 🧪 Tests

`make test` runs every `scripts/tests/test-*.sh` through a plain bash runner, no framework and no
extra formula to install. Nothing in the suite touches the real Homebrew or the real `$HOME`: each
case is handed a throwaway one. The one exception only reads: `test-leak-denylist.sh` takes its list
from the real private repo.

One file goes through the runner too: `./scripts/tests/run.sh test-doctor.sh`. A test file started by itself
stops at its first line, because without the runner's scratch directory its cases would write to real
paths. The runner refuses a file without that line.

| File | What it pins down |
|------|-------------------|
| `test-brew-maintenance.sh` | The action/report split, against a fake `brew` that logs every call |
| `test-brew-nudge.sh` | The reminder's thresholds, that its default is the one `doctor.sh` and `docs/HOMEBREW.md` use, and that it stays under 5 ms per call |
| `test-install.sh` | That `--dry-run` describes the real run exactly and creates nothing |
| `test-doctor.sh` | That the `REQUIRED` list and the `Brewfile` have not drifted apart |
| `test-private-sync.sh` | The secret screen, from both sides, that a refused push copies nothing, that an empty local file is never pushed over the repo's copy, and that the scope table in `docs/PRIVATE.md` and the README's layout block name every file in the map |
| `test-git-identity.sh` | That the public identity map and the README agree, row for row, and that no work address leaks in |
| `test-leak-denylist.sh` | That no tracked file names anything in `leak-denylist`, a list of company and client names kept in the private repo so that listing them does not publish them. Skipped with a visible note when the private repo is absent |
| `test-bash-guard.sh` | That the Bash hook asks for every action of its list, sends the mixed ones back to Claude, stays out of everything else, what each card says, and its words for the ear |
| `test-rainbow-separator.sh` | That the line after each command fills the terminal in a single row, follows a resize, starts no program and uses the palette at half intensity |
| `test-claude-settings.sh` | That `claude/settings.json` carries no `autoMode.environment`, which `/auto-mode-setup` fills with a description of a possibly private repo, and that every hook and status line command it names is a tracked, executable file `links.sh` links, and that `docs/CLAUDE-CODE.md` explains every setting. Also that this repo's `.claude/settings.json` asks before every `make` target that installs, links or touches the private repo |
| `test-claude-settings-fix.sh` | That `claude-settings-fix` starts nothing while the link is intact, starts Claude in the repo when it is broken, and that the prompt carries the key diff (and no false diff for a copy that only changed format) |
| `test-claude-settings-nudge.sh` | That the greeting's settings reminder stays quiet while the link is intact or there is no `settings.json`, speaks in one line when it is broken, keeps its pink rule and 🔗, and stays under 5 ms per call |
| `test-statusline.sh` | The status line's project icon (the marker table's precedence, the one-level-down pass for frameworks and languages, and that a bare `Makefile` picks nothing), that the box's rows line up, that empty usage fields stay empty, that the context window and the effort level follow the model with no stray separator when one is missing, that the icons of the three rows stay in one column, with the voice icon too, and the bars fill in proportion at any length, where the context bar's zones start against the model's whole window, what the branch and diff cells read in each git state, and that decimals, odd folder names, a failing `lolcat`, a missing locale or broken JSON do not break it |
| `test-colors-check.sh` | That `colors-check.sh` exits 1 on a drifted Starship colour, a stale colour count or a stale copy of it, an unreadable core table, an undocumented fish theme hex, and FZF or statusline code that no longer matches its quote in `COLORS.md` |
| `test-backup-check.sh` | That `make backup-check` exits 1 on every way work can still be only on the disk, one at a time against a baseline that passes, and that a `launchd` agent only warns |
| `test-readme.sh` | That the README's lists which restate the tree still match it, in both directions, and the table on this page too: the Make targets table, the `conf.d` and `functions` lists, the load order diagram's numbers and the symlink table. Also that no fish file writes a universal variable |
| `test-doc-links.sh` | That every relative link in the README, `CLAUDE.md` and `docs/` reaches a file and a heading that exist |
| `test-slack-clip.sh` | That `slack-clip` keeps the promises its header makes for Slack: no URL and no markdown marks in the plain text, one `<div>` and no `<p>`, and the tags each mark becomes |
| `test-speak.sh` | What `speak` reads of a markdown text and what it leaves out, that a long text reaches the model in short parts with no sentence lost, who goes first in the line, that nothing starts over an open microphone or a busy keyboard, that a text cut by a dictation is said again and when it is not, that `stop` ends its own process and no other, and the files and index it writes. Also that `docs/VOICE.md` tells the seconds the script applies. Against a fake engine and player |
| `test-speak-replies.sh` | That the hook reads only the 🔊 paragraph at the end of a reply, a question or a permission, keeps the topic of each session, stops with the answer, does nothing when it is off or nobody is in front, and never fails. Also that `/speak` is done without reaching Claude, that `speak claude on` and `off` set how new sessions start and leave the open ones alone, and that the hook and the status line's icon agree on it |
| `test-transcribe.sh` | How `transcribe` turns Whisper's subtitles into paragraphs, times or subtitles, and that it names the stretches that repeat themselves, against a fake Whisper |
| `test-voice-setup.sh` | That `voice-setup` never puts a file in its place with another hash, nor replaces a good model with a failed download, that `--check` and `--status` change nothing, and that the real list of models is well formed |
| `test-strait-update.sh` | That `strait-update --check` changes nothing, that a download with another bundle identifier or a broken signature never replaces the installed app, that a patch is built in and signed with the local certificate whose designated requirement survives a rebuild, and that a patch which no longer applies leaves the installed app alone, against a fake releases API and a two-line package |

## Why some of them exist

Two of these exist to prove a negative, which is the harder half. `brew-maintenance` takes its brew
executable and its stamp path from environment variables, so a fake `brew`
can record what it was asked to do: that log is what shows `upgrade` is never invoked with
`--greedy`. And `test-install.sh` plans one throwaway `$HOME` and installs into a second, so a dry
run that quietly created a directory would fail the suite rather than be trusted.

`test-doctor.sh` guards the one thing about `doctor.sh` that rots in silence. Its list of required
binaries is written by hand, so a formula added to the `Brewfile` and forgotten there gets installed
by `make brew` and then never checked again. Nothing breaks when that happens, which is the problem.

`test-private-sync.sh` tests the secret screen from both sides, because both sides can fail. A
screen that misses a credential lets one into a git history, which is the failure the whole script
exists to prevent. A screen that fires on `PasswordAuthentication no` is worse in practice: a check
that cries wolf on ordinary `ssh_config` gets bypassed within a week and then protects nothing. It
also pins down that a refused push copies **nothing**, not even the files that passed, and that the
screen reports line numbers without ever printing the secret it matched.

`test-git-identity.sh` guards a mistake that never announces itself. Which address a commit is
authored with is decided by `git/config`, and an `includeIf` pointing at a path that is not there
does not fail: it applies nothing, so that directory is left with no address. With
`user.useConfigOnly` git then refuses to commit, and without it git would invent an address from the
login and the hostname, write the commit, sign it and push it. The only symptom of that appears much
later, when GitHub does not match the address to the account and the contributions quietly vanish.
So the test asserts that every include resolves, that no identity file is orphaned, that the
README's table and the config agree address by address, that no tracked file carries an address
other than the personal one, that `git/config` sets no default address and does set
`useConfigOnly`, and that `git/allowed_signers` trusts only the signing key, for the personal address.

## Tests and doctor

`make doctor` is the complement. It checks the machine, while `make test` checks the scripts.
