# 🗝️ Machine-private config (the second repo)

**This repo is public.** So the handful of files that name real machines cannot live in it, and
until they live somewhere they exist on exactly one laptop.

They go in a separate **private** repo, `~/.dotfiles-private` by default, driven from here:

| Command | What it does |
|---------|--------------|
| `make private-init` | Create the local private repo. No remote, no push |
| `make private-status` | What differs between `$HOME` and the repo, and whether anything has left this machine |
| `make private-scan` | Run the secret screen alone, changing nothing |
| `make private-push` | Screen, copy, commit, and push if a remote exists |
| `make private-pull` | Restore into `$HOME`, moving anything in the way to `~/.dotfiles-backup/<timestamp>/` first |

Add `--dry-run` to any of them by calling the script directly:
`./scripts/private-sync.sh push --dry-run`.

The live copy is always the one in `$HOME`. The repo holds copies, so edit `~/.ssh/config.private`
as you always did and push afterwards. Editing the copy inside `~/.dotfiles-private` instead gets
you a change that the next `private-push` silently overwrites.

## No, it does not sync by itself

Deliberately. There is **no git hook, no daemon, no scheduled job and no CI step** that copies
these files, and `make private-push` is the only thing that ever commits to the private repo or
pushes it. (`make memory-snapshot` writes `claude-memory/` into it, and leaves the commit to the next push.)

A pre-push hook was the obvious way to automate it and it is the wrong shape here. It would read
`~/.ssh` and commit on every push to *this* repo, so a routine documentation change would quietly
publish whatever your SSH config happened to say at that moment, and the screen below would be
deciding on its own whether that was acceptable. Copying private data is worth one deliberate
command.

What replaces the automation is being told. `make doctor` and `make private-status` report each
kind of drift separately:

| Doctor says | It means |
|-------------|----------|
| `has never been pushed` | a file in the map has no copy in the repo at all |
| `differs from the pushed copy` | you edited the live file and did not push |
| `is empty here but not in the repo` | a new machine where `make link` left the file empty. Pull, never push: `make private-push` skips it rather than empty the repo's copy |
| `is N commit(s) ahead of its remote` | committed locally, still only on this laptop |
| `is N commit(s) behind its remote` | the remote has commits this clone has not pulled |
| `has diverged from its remote` | both sides have commits the other lacks, so a push would be rejected. Reconcile by hand |
| `has no remote` | nothing is backed up off this machine at all |

Both read the remote as of the last fetch, so they stay offline.

So the routine is: edit the live file, and the next `make doctor` tells you it is out of step.

## What is in scope, and what it is worth

`scripts/private-files.sh` is the map, and it lists **files, never directories**. That is the whole
safety property rather than a style choice: `~/.aws/config` can hold nothing but SSO profiles, and
a single `aws configure` writes long-lived keys to `~/.aws/credentials` right beside it. A glob over
`~/.aws` would sweep that into a commit on the next push. Adding a line to the map has to be a
decision.

| File | What it actually contains | Is it a credential? |
|------|---------------------------|---------------------|
| `~/.ssh/config.private` | Host aliases: hostnames, the user to log in as, the odd non-default port | **No.** The keys are in 1Password |
| `~/.config/git/config.private`, `identity-work` | Which directories commit with the work address | **No.** But it names the employer |
| `~/.config/git/allowed_signers-work` | The public signing key for the work and personal addresses, for local signature checks | **No.** A public key, but it names the employer |
| `~/.config/finicky/finicky.ts` | Link routing rules, naming the work Chrome profiles | **No.** Same reason |
| `~/.config/manual-duplex/config` | The printer queue (part of its MAC), the calibrated pass order and a hand-written flip message | **No.** Machine-specific, restored before reinstalling the tool |
| `~/Library/Application Support/Strait/config.json` | Each display's calibrated size and position in millimetres, keyed by display UUID | **No.** But the UUIDs identify this machine's displays, and the numbers took a calibration session |

Beside the map, `make memory-snapshot` writes `claude-memory/`: the Claude Code memory of the repos
`make backup-check` watches (this repo, the private one, and any named in
`~/.config/backup-check/repos`), which lives in `~/.claude/projects/` outside every repo. It is a separate command rather
than a line in the map because it copies folders, and it is not screened, since memory notes are
not where credentials go. `make backup-check` fails while the snapshot is out of date.

`leak-denylist` is edited in the private repo itself, since it has no live copy in `$HOME`. It
lists the company and client names that `test-leak-denylist.sh` looks for in this repo.

The SSH hosts grant access to nothing. They are a **target list**, which is a different and smaller
risk: publishing them would hand over the enumeration step, and if the hosts belong to a
client it is their confidentiality and not only yours.

Private fish functions are a third kind again, and where they go is worth stating because it is easy
to get wrong. A wrapper for a personal project holds nothing secret. What it holds is a **description
of its owner**: a project name, a path under `~/Projects`, and a `--description` line saying what the
command does.
That is not machine-private, it is person-private, and a public repo is exactly the wrong place for
it.

They go in `~/.config/fish/functions-private`, a real directory, and `02-local-bin.fish` adds it
to `$fish_function_path`. That indirection is not decoration: `~/.config/fish/functions` is a
**symlink into this repo**, so a function dropped there is one `git add .` away from being
published, and it will not look like a mistake until it is one.

## Why plaintext in a private repo, and not encrypted in this one

Encrypting a blob into this public repo was the obvious alternative and it loses on three counts.
It costs a passphrase you can never lose, it turns every change into a diff you cannot read, and git
keeps every old ciphertext forever, so rotating that passphrase would not protect the versions
already pushed. For a target list with no credentials in it, that trade does not pay. The private
repo gives real diffs, restoring is a `git clone`, and it adds no tool that is not already installed.

GitHub Actions secrets are not an option for this at all, whatever they look like: they are
write-only. `gh secret set` writes one and `gh secret list` shows names, but no API returns a value,
and Actions redacts them from logs on purpose. You could push a config there and never get it back,
and an update overwrites with no history.

## The screen

Every file is screened before it is copied, because the ceiling of these files sits far above their
current contents. `ssh_config` accepts `ProxyCommand`, which is exactly where people end up embedding
tokens, and its comments are a note-taking surface. The screen looks for private key blocks, AWS
keys and session tokens, GitHub, Slack and `sk-` style tokens, and assigned passwords, passphrases or
secrets.

Two behaviours worth knowing, both covered by `test-private-sync.sh`:

- **A refused run refuses everything.** If one file trips, nothing is copied, not even the files that
  passed. Screening per file and copying as it went would leave the clean half staged beside a
  rejected run, and the next push would carry it without ever having said so.
- **It reports line numbers, never the line.** A check that echoes the secret it caught has just
  copied it into your scrollback and your terminal log.

Ordinary configuration does not trip it. `PasswordAuthentication no`, `IdentityFile`, `ProxyJump` and
the word "secret" in a comment are all tested as clean, because a check that cries wolf on real
`ssh_config` gets bypassed within a week and then protects nothing.

## Creating the remote is a manual step

`make private-init` stops at a local repo and prints the commands rather than running them. Creating
the remote is what publishes the host list, and it is the one step here that cannot be taken back:

```bash
gh repo create dotfiles-private --private --source ~/.dotfiles-private --remote origin \
  --description "🔐 🗝️ The private half of my .dotfiles: SSH hosts, work git identity, Finicky rules… and nothing that grants access"
gh repo view dotfiles-private --json isPrivate   # confirm before pushing
make private-push
```

That last clause of the description is not decoration. It records the invariant this repo
is built around, where the next person to wonder whether a key belongs in there will
actually read it.

`make doctor` reports this too. It warns when a mapped file has never been pushed, when the local
copy has drifted from the pushed one, and when the repo has commits that never left the machine,
because a file being `0600` says nothing about whether a copy of it survives this laptop.

## On a new machine

```bash
git clone git@github.com:<you>/dotfiles-private.git ~/.dotfiles-private
make private-pull
```
