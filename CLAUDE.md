# Working in this repo

Instructions specific to `~/.dotfiles`. The global rules in `~/.claude/CLAUDE.md` still
apply, this file only adds what is particular to this repo.

## This repo is public

`sergio-santiago/.dotfiles` is a **public** GitHub repo. Nothing machine-private goes in
it: no hostnames, no usernames for real hosts, no account ids, no tokens, no paths that
identify a client. The private half lives in a separate private repo, driven by
`make private-push` and declared in `scripts/private-files.sh`.

Person-private counts too, not only machine-private: a function whose name, path or
description says what you are working on belongs on the private side even with no secret
in it.

**The trap.** `~/.config/fish/functions` is a symlink
*into this repo*, so a file written there is inside the public repo no matter how it got
there, and `git status` shows it as untracked rather than as a problem. Writing to
`~/.config/...` is not the same as writing outside the repo. Private fish functions go in
`~/.config/fish/functions-private/`, a real directory added to `$fish_function_path` by
`02-local-bin.fish`. It is not backed up as a directory: `scripts/private-files.sh` lists
files, so a function there is backed up only once it is added to that map by name.

The same holds for every path `scripts/links.sh` links into the repo, not only that one.
Whole directories: `~/.claude/rules`, `~/.claude/hooks`, `~/.claude/skills/speak` and `shh`, `~/.config/fish/conf.d`,
`~/.config/fish/functions` and `~/.config/bat/themes`. Single files that tools write to:
`~/.claude/CLAUDE.md`, `~/.claude/keybindings.json`, `~/.claude/settings.json` and `~/.config/git/config`. There is no
`~/.gitconfig`, so `git config --global` and `gh auth setup-git` write into the repo's
`git/config`. Person-private Claude content goes in `~/.claude/skills`, where only `speak` and `shh` are linked.

## Documentation drift is this repo's recurring defect

Docs here go stale faster than anything else, because most facts in the README are
duplicated from code, and a global "review the docs before committing" rule is too vague to
act on.

Two mechanisms, and they split the work by whether a machine can check the claim.

### Mechanism one: tests, for anything comparable

Where a doc claim restates something in code, a test compares the two, so drift becomes a
failing test rather than a thing to remember. These already exist:

| Test | Compares |
| --- | --- |
| `test-install.sh` | the README's `ln -sfh` block against `scripts/links.sh`, as source→destination pairs |
| `test-doctor.sh` | the `Brewfile` against `doctor.sh`'s `REQUIRED` list, in both directions |
| `test-private-sync.sh` | that `doctor.sh` and `private-sync.sh` source the same private file map, and the scope table in `docs/PRIVATE.md` and the README's layout block against it |
| `test-readme.sh` | the README's *Make targets* table against the `Makefile`, the table in `docs/TESTS.md` against `scripts/tests/test-*.sh`, the README's *conf.d/ files* and *functions/ directory* lists and the load order diagram's numbers against `fish/`, and the symlink table against `scripts/links.sh`, all in both directions. Also its claim that nothing in `fish/` writes a universal variable |
| `test-claude-settings.sh` | every hook and status line command in `claude/settings.json` against a tracked, executable file that `scripts/links.sh` links, and the `ask` list in `.claude/settings.json` against the `Makefile` |
| `test-doc-links.sh` | every relative link in the README, this file and `docs/` against the files and headings it points at. External links are not checked |
| `test-slack-clip.sh` | the promises in `slack-clip`'s own header about what Slack needs |
| `test-git-identity.sh` | the README's git identity table against `git/config` and its `config-*` files, by domain, `git/allowed_signers` against `user.signingkey`, plus no stray address in the public repo |
| `test-leak-denylist.sh` | every tracked file against the names in the private repo's `leak-denylist`, the guard for *This repo is public*. Add a name there, never here |
| `test-speak.sh` | the seconds of the line in `docs/VOICE.md` and in `speak`'s own header against its constants |
| `test-claude-settings.sh` | the keys of `claude/settings.json` against `docs/CLAUDE-CODE.md`, so a new setting is explained |
| `test-voice-setup.sh` | the revision of the voice in `scripts/voice/models.txt` against the catalogue `engine.py` uses |
| `test-brew-nudge.sh` | the two visual claims `docs/HOMEBREW.md` makes about the reminder: the `▌` rule and its orange/cyan colours. Also its default of 7 days, against `brew_nudge.fish` and `doctor.sh` |
| `colors-check.sh` | Starship's declared colours against `docs/COLORS.md`, its total count and every copy of it in the prose, the fish theme's hexes, and the FZF and statusline code `COLORS.md` quotes. `test-colors-check.sh` proves it fails on drift |

**When you add a doc claim that restates code, add the comparison to a test.** When you
cannot, see mechanism two.

### Mechanism two: this lookup, for everything else

Before committing, find every file you touched in the left column and check the right one.
This is deliberately a lookup and not an instruction to re-read the README.

| If you changed | Check |
| --- | --- |
| `scripts/links.sh` | README *Repository layout & symlink map* table and its diagram, and the `ln -sfh` block under *Symlink configs*. `test-readme.sh` and `test-install.sh` cover the table and the block, not the diagram |
| `Brewfile` | README *CLI tools* and *Apps (casks)* tables, and `doctor.sh`'s `REQUIRED`. Note a formula whose binary has a different name needs the mapping in `test-doctor.sh` too, and a formula from a third-party tap needs its `brew trust` line in the Makefile's `brew` target |
| `scripts/bin/brew-maintenance` | `docs/HOMEBREW.md` (steps table, sample output, stamp path), and the `brew_nudge` threshold if the stamp format changed |
| `scripts/strait/patches/` or `scripts/bin/strait-update` | `docs/STRAIT.md` (*The temporary patch*, *Known limitations*), `docs/NEW-MACHINE.md` step 7, and `test-strait-update.sh`. Deleting the last patch means the official build again: say so in all three |
| `scripts/bin/speak`, `transcribe` or `voice-setup`, or `scripts/voice/` | `docs/VOICE.md` (*Quick reference*, usage, *The models*, *Updates*), and the usage text in the command's own header. A new version of Phonon changes `models.txt`, and one of the voice catalogue also `CATALOG` in `engine.py` |
| `Makefile` targets | README *Make targets* table (`test-readme.sh` compares the names, not the descriptions) |
| added or removed a test file | the table in `docs/TESTS.md` (`test-readme.sh` compares the names), and the table above if it compares a doc with code |
| `fish/conf.d/` filenames or numbering | README *Fish load order* diagram and the *conf.d/ files* list |
| `fish/functions/` | README *functions/ directory* list |
| any colour, anywhere | `docs/COLORS.md` and `make colors-check` |
| `scripts/private-files.sh` | `docs/PRIVATE.md`, which lists what is in scope and what it is worth, and the README's layout block |
| the `gh repo create` hint printed by `private-sync.sh init` | the same command in `docs/PRIVATE.md`, *Creating the remote is a manual step*. That copy carries the repo description, the script's is the short form, and they have to stay compatible |
| the README or `.gitignore` heredocs inside `private-sync.sh init` | the live copies in `~/.dotfiles-private`. `init` only writes them when the repo does not exist yet, so an existing clone keeps the old text: regenerate into a temp dir with `DOTFILES_PRIVATE=/tmp/x private-sync.sh init`, copy the file across, and commit it there too |
| `.claude/settings.json` or a `Makefile` target that changes the machine | the `ask` list in `.claude/settings.json`, `docs/CLAUDE-CODE.md` (*Permissions*), and `test-claude-settings.sh` |
| `claude/settings.json` | `docs/CLAUDE-CODE.md` (*Permissions*, *Connectors*, *Defaults*), and `test-claude-settings.sh` |
| `claude/statusline.sh` | the script's own header (layout diagram, inputs, dependencies), `docs/CLAUDE-CODE.md` (*The status line*), and `test-statusline.sh` if `LANG_MARKERS`, the box layout or the context bar's window or zones changed. `COLOR_` lines are quoted in `docs/COLORS.md` and checked by `make colors-check` |
| `claude/rules/` or `claude/CLAUDE.md` | `docs/CLAUDE-CODE.md` (*Rules*) |
| `claude/hooks/bash-guard.py` or `guard_cards.py` | `docs/CLAUDE-CODE.md` (*Permissions*), which lists what it asks for, and `test-bash-guard.sh`. An odd command is not a reason to add a pattern: the header says why |
| `claude/hooks/speak-replies.py` , `claude/skills/speak/`, `claude/skills/shh/` or `claude/keybindings.json` | `docs/VOICE.md` (*Quick reference*, *Claude Code out loud*) and `test-speak-replies.sh` |
| `.shellcheckrc` disable list | the reason comment for each code in the file itself, which the README's `make lint` row points to |
| `ssh/config` include order | the rationale comment in the file itself, and the README's SSH section |
| an alias in `fish/conf.d/08-aliases.fish` | only if it is one of the few the README names as examples. The README does **not** enumerate aliases, and it should stay that way |

## Claims that cannot be kept true

Some numbers in the docs are point-in-time measurements, not invariants. Do not "correct"
them from a measurement taken inside an agent session: this environment inherits exported
variables from the launching shell, so a naive timing here is not what a real terminal
sees.

Currently marked as measured rather than guaranteed:

- the login shell timing in `docs/HOMEBREW.md`, *The reminder*
- `brew_nudge`'s per-call cost, in the same paragraph and in the `brew_nudge.fish` header

If you cannot verify a number the way it was originally measured, leave it and say so.
Prefer deleting an unmaintainable number over inventing a fresh one.

## Before committing

Run all four. They are the repo's own contract:

```sh
make test          # the suite
make colors-check  # palette drift
make lint          # shellcheck and fish's own parser, zero findings
make doctor        # the live environment
```

`make doctor` reads the real `$HOME`, so treat its output as information about this
machine, not as a verdict on the change.

## Never do these without asking

- run `install.sh` for real, change the default shell, or install, update or remove packages
- create the private repo's **remote**, or push to it. `make private-init` deliberately
  stops at a local repo, because publishing a host list cannot be undone
- rewrite git history, or force-push anything
- touch `~/.ssh` keys, the 1Password agent, or the global git config

`.claude/settings.json` turns the `make` targets behind the first two into a permission
prompt, in this repo only, since the global settings allow every `make`. A new target
that installs, links or writes to the private repo goes into that list too.
