# 💻 Setting up a new Mac

The whole restore, in the order that works. Each step only needs what the steps before it
installed, which is the reason for the order: the SSH key lives in 1Password, so nothing can
be cloned over SSH until 1Password is running and `make link` has pointed `~/.ssh/config` at
its agent.

Nothing here is all-or-nothing. Steps 1 to 5 are the base. Everything after that is a menu:
install what this machine needs and skip the rest.

---

## 1. Sign in and install 1Password

1. Sign in to the App Store with your Apple ID, so the App Store apps below can install.
2. Install **1Password** from [1password.com/downloads/mac](https://1password.com/downloads/mac),
   sign in, then enable **Settings → Developer → Use the SSH agent**. It holds the SSH key for
   GitHub and signs every commit (`op-ssh-sign` in `git/config`). Until the app is there, every
   `git commit` fails with `cannot exec op-ssh-sign`.

## 2. Homebrew and this repo

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
# The installer does not put brew on this zsh session's PATH. fish does it later on its own
eval "$(/opt/homebrew/bin/brew shellenv)"

# HTTPS, because SSH does not work yet: ~/.ssh/config is created by `make link` below
git clone https://github.com/sergio-santiago/.dotfiles.git ~/.dotfiles
cd ~/.dotfiles
make link-dry        # read the plan first
make install         # Brewfile (trusting its two items from other taps) + every symlink
make default-shell   # fish as the login shell

# SSH works from here on, so switch the remote to it
git remote set-url origin git@github.com:sergio-santiago/.dotfiles.git
```

## 3. The private half

```bash
git clone git@github.com:sergio-santiago/dotfiles-private.git ~/.dotfiles-private
make private-pull
```

It restores SSH hosts, the work git identity and its signers file, the Finicky rules, the manual-duplex settings and Strait's display layout. See [PRIVATE.md](PRIVATE.md).

On a first machine, with no copy to restore, write your SSH hosts in `~/.ssh/config.private` by hand:
`make link` left it there empty, with mode `0600`.

## 4. Apps installed by hand

These carry their own updater or come from the App Store, so Homebrew would only add a stale
version record on top. The few apps that do **not** update themselves (Finicky, the Nerd Font, NoLive,
noTunes) are in the `Brewfile` instead and arrived with `make install`.

**Needed by this repo's configuration**

| App | Where | Why it is needed |
|-----|-------|------------------|
| Google Chrome | [google.com/chrome](https://www.google.com/chrome/) | The Finicky rules name it as the default browser and route links to its profiles |
| iTerm2 | [iterm2.com](https://iterm2.com/) | The terminal. Load its preferences from `~/.dotfiles/iterm`, see the README's *iTerm2 Configuration* |
| Claude Code | `curl -fsSL https://claude.ai/install.sh \| bash` | Everything under `claude/` configures it |

With Chrome installed and its profiles signed in, open Finicky once and accept it as the default
browser. Its rules name each Chrome profile by its directory (`chrome://version` → *Profile Path*,
e.g. `Default` or `Profile 2`), not by its display name, so Finicky needs **no Full Disk Access**: do
not grant it. A display name would make it read Chrome's `Local State`, which macOS only allows with
that permission, and that permission lets an app read every file in the account. If a profile is ever
recreated its directory can change, and the rule has to follow it.

**Everyday apps**

| App | Where |
|-----|-------|
| Raycast | [raycast.com](https://raycast.com/) |
| Visual Studio Code | [code.visualstudio.com](https://code.visualstudio.com/) |
| OrbStack | [orbstack.dev](https://orbstack.dev/download). The Docker engine, faster than Docker Desktop on a Mac. Free for personal use only, work use needs a paid licence. On first run it writes a line into `fish/config.fish` and `ssh/config`, both symlinked into this repo: discard them with `git checkout`, its tools already land in `/usr/local/bin` and it does not add them again |
| Claude | [claude.com/download](https://claude.com/download) |
| ChatGPT | [chatgpt.com](https://chatgpt.com/) |
| Claude Usage Tracker | [GitHub releases](https://github.com/hamed-elfayome/Claude-Usage-Tracker/releases) |
| Spark | [sparkmailapp.com](https://sparkmailapp.com/) |
| WhatsApp | App Store |
| MeetingBar | App Store |
| Caffeine | [caffeine-app.net](https://www.caffeine-app.net/) |
| Logi Options+ | [logitech.com](https://www.logitech.com/software/logi-options-plus.html) |

[NoLive](https://github.com/syscl/NoLive) hides the pill macOS 27.3 shows in the menu bar while an app
controls the pointer or the keyboard, as Strait does. The `Brewfile` installs it, but it has to be
started and given access to two settings files once:

```bash
nolive install   # start it now and at login
nolive grant     # approve the two prompts
nolive status    # everything should read granted and running
```

It also hides the warning for any new app that asks for that control, so look at the list in
**Settings → Privacy & Security → Accessibility** now and then.

**Depending on the job**

| App | Where |
|-----|-------|
| Slack | [slack.com](https://slack.com/downloads/mac) |
| Linear | [linear.app](https://linear.app/) |
| OpenIDEA | [openidea.sh](https://openidea.sh/), only when a job needs it. Updates itself. The tracked iTerm profile opens ⌘+clicked `path:line` in it |
| OBS | [obsproject.com](https://obsproject.com/download) |
| WireGuard | App Store |

Chrome's web apps (YouTube Music, Calendar, Meet) come back on their own once Chrome sync is on.

Raycast is used with Store extensions only, no custom hotkeys, snippets or quicklinks, so there is
nothing to export. Reinstall these from the Raycast Store: **Brew**, **Clean Keyboard**,
**Google Chrome**, **Kill Process** and **Visual Studio Code**.

## 5. Claude Code, the parts outside this repo

```bash
gh auth login        # gh itself (PRs, issues, API), and the HTTPS credential helper git/config uses
claude mcp add --scope user --transport http context7 https://mcp.context7.com/mcp
```

The second command adds the Context7 MCP server. MCP servers live in `~/.claude.json`, outside the
repo, so nothing here brings it back. It gives Claude current library docs, and tells it when to look
them up.

Slack and Gmail come from the claude.ai connectors of the signed-in account: connect them there.
`claude/settings.json` denies their tools that send anything in your name, see
[CLAUDE-CODE.md](CLAUDE-CODE.md#connectors).

Claude Code keeps its per-project memory in `~/.claude/projects/`, outside every repo. The private
repo holds a snapshot of it in `claude-memory/`, and its README says how to restore it. Take a fresh
snapshot by hand before leaving a machine, because nothing keeps it in sync.

## 6. Two-sided printing (manual-duplex)

For a printer without a duplexer. It prints one side, tells you how to turn the stack, then
prints the other. Source: [yasasalwis/macos-manual-duplex](https://github.com/yasasalwis/macos-manual-duplex).

The settings that matter live in `~/.config/manual-duplex/config`: the printer queue, the pass
order found by calibration, and `FLIP_HINT`, the message shown before the second pass. The default
message does not describe what this printer needs, so the one in use was rewritten by hand, and
that file is kept in the private repo.

**Order matters:** run `make private-pull` (step 3) *before* the installer. `install.sh` ends by
running `--setup`, which loads the config it finds and saves it back, so a restored `FLIP_HINT`
survives. The other way round, setup writes the default message.

```bash
git clone https://github.com/yasasalwis/macos-manual-duplex.git /tmp/manual-duplex
cd /tmp/manual-duplex && chmod +x install.sh manual-duplex.sh && ./install.sh
```

Setup asks for the printer and prints a two-sheet calibration. Redo it any time with
`~/.local/bin/manual-duplex --calibrate`, and check the result with `--doctor`.

## 7. Physical pointer crossing (Strait)

Only for a desk with several displays of different sizes. [Strait](https://github.com/seiry/strait)
moves the pointer between displays by their size in millimetres rather than macOS's logical points.
Why, how it was calibrated and what was ruled out: [STRAIT.md](STRAIT.md).

**Order matters, as with manual-duplex:** run `make private-pull` (step 3) first, so Strait's layout
is already in `~/Library/Application Support/Strait/config.json` when it starts.

```bash
strait-update          # latest release into /Applications, then opens Strait and the Accessibility pane
```

While `scripts/strait/patches` holds a patch, this builds Strait from source with the Command Line
Tools, which the Homebrew install already brought, and creates the local signing certificate on its
first run. See [STRAIT.md](STRAIT.md#the-temporary-patch).

Grant **Accessibility** to Strait in the pane it opens, then quit and reopen Strait from its menu
bar icon. Check it took with `jq .trusted "$HOME/Library/Application Support/Strait/status.json"`,
which prints `true`.

If this Mac's built-in display is new to the layout, Strait adds it with an estimated size: type in
its row from [STRAIT.md](STRAIT.md#the-calibrated-layout). `brew-maintenance` says when a newer
release exists, and `strait-update` installs it. A patched build keeps the Accessibility grant across
updates, the official one needs it again each time.

## 8. Voice models (speak, transcribe)

```bash
make voice-setup
```

It downloads Whisper and the voice, and prints three links for Phonon, which needs a free Hugging Face
account with its terms accepted. Download those files and run it again. See [VOICE.md](VOICE.md#the-models).

`speak claude on` makes the new Claude Code sessions talk. Dictation needs the microphone allowed for iTerm
in **Settings → Privacy & Security → Microphone**, and macOS asks the first time. The voice needs nothing.

## 9. Projects with their own dependencies

Each project installs its own, from a `Brewfile` and setup steps in its own repository. Nothing
here installs a dependency that only one project uses.

## 10. Check

```bash
make doctor
```
