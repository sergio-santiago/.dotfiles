# 🍺 Homebrew maintenance

```bash
bm                      # the usual run
bm --check              # report what is pending, change nothing
make brew-maintenance   # same thing, from the repo
```

`scripts/bin/brew-maintenance` runs the maintenance steps and prints one summary. `bm` is the
fish alias, and `make link` puts the command on your `PATH`, so it also works from bash, zsh
and anything else that can find a binary.

**Actions decide the exit status, reports never do.** That split is the point of the script:

| Step | Class | Effect |
|------|-------|--------|
| `brew update` | action | refreshes the package index |
| `brew upgrade` | action | installs what is outdated |
| `brew cleanup` | action | reclaims disk space |
| `brew autoremove` | action | drops orphaned dependencies |
| `brew doctor` | report | counted and shown, never fatal |
| self-updating casks | report | listed with brew's record beside the version available |
| Strait | report | says when a newer [Strait](STRAIT.md) release exists, only if it is installed |
| voice | report | says when a [voice model](VOICE.md) has a newer file, only if they are installed |

Two things follow from it. `brew doctor` exits 1 for any warning it has, and its own output asks
you to ignore those warnings, so a run that inherited that status called a healthy machine broken.
And because the steps are independent rather than chained with `&&`, a failed `brew update` no
longer cancels cleanup, autoremove and the review: upgrade still has a cached index to work with.
Exit 0 means every action succeeded, whatever doctor had to say.

## Casks that update themselves

Some casks carry their own updaters, so Homebrew's receipt records the version *it* installed rather
than the one now on disk. Reported, and left alone on purpose. None of the casks in the `Brewfile`
is one of these. The example is from when `iterm2` was still installed as a cask:

```
Casks with their own updater, left alone:
  iterm2         brew records 3.5.0      latest known 3.6.0
```

The app was already current: its bundle reported 3.6.0, so what was behind was the bookkeeping, not the
software. `brew upgrade --cask --greedy` would download a whole app to install a version already
installed. The command to correct the record is printed if you ever want it, and never run for you.

These lines stay green rather than yellow. They are not work to do, and a colour that appears on
every single run stops being read.

The drift does not repair itself. A cask with `auto_updates: true` is skipped by `brew upgrade`, so
brew never rewrites its receipt unless you force it, which is what `--greedy-auto-updates` is for.
That matters in one case only: if the receipt names a dependency you no longer have, `brew doctor`
reports a missing dependency that nothing actually misses. Forcing the upgrade once regenerates the
receipt and clears it.

## The reminder

A finished run is recorded in `~/.cache/brew-maintenance/last-run`, the only place that knows
when maintenance last happened. Two surfaces read it:

- **the fish greeting**, through `brew_nudge`, which prints one line once the last run is
  7 days old or older, set off by a blank row and an orange `▌` rule in the left margin.
  The body stays dim so it never competes with the prompt, and `bm` is painted
  cyan as the only actionable token. Two file reads and no subprocess: 0.24 ms against a
  215 ms login shell, measured on one Mac in August 2026 rather than guaranteed.
  `test-brew-nudge.sh` is what holds the line, at under 5 ms per call, and it compares the
  blank row, the rule and both colours too.
  Tune it with `set -g brew_nudge_days 14` in a `conf.d` file, or silence it with `0`.
- **`make doctor`**, which can afford the expensive question the greeting cannot. It reports the
  age of the last run, the age of the package index, and how many packages are outdated, read
  offline in about half a second.

It is a suggestion and nothing else. No daemon, no scheduled job, no background refresh, and
nothing that updates a package without you asking. `bm --check` answers "what is pending" at any
time, and `--check` writes no stamp, because looking is not maintaining.
