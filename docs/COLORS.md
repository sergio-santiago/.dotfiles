# Linked Data Dark Rainbow - Color Palette

Unified color scheme for terminal workflow. All 28 unique colors extracted and verified from actual configuration files.

## 🎨 Color Palette

### Core Colors (10)
Primary colors are used across all tools:

| Color      | Hex       | RGB             | Primary Usage                      |
|------------|-----------|-----------------|------------------------------------|
| **Black**  | `#000000` | `0, 0, 0`       | Backgrounds, text on bright colors |
| **White**  | `#FFFFFF` | `255, 255, 255` | Primary text, foreground           |
| **Red**    | `#FF4D4D` | `255, 77, 77`   | Errors, keywords, deleted items    |
| **Orange** | `#FFB86C` | `255, 184, 108` | Numbers, warnings, languages       |
| **Yellow** | `#FFEC99` | `255, 236, 153` | Git status, TODOs                  |
| **Green**  | `#44F373` | `68, 243, 115`  | Success, directories, added items  |
| **Cyan**   | `#7FFFD4` | `127, 255, 212` | System context, Docker             |
| **Blue**   | `#68D5FF` | `104, 213, 255` | Functions, constants, identifiers  |
| **Purple** | `#C6A7FF` | `198, 167, 255` | Types, selection, time             |
| **Pink**   | `#FF6CD4` | `255, 108, 212` | Operators, symbols                 |

### Extended Colors (8)
Additional colors for specialized syntax highlighting:

| Color                 | Hex       | RGB             | Usage                               |
|-----------------------|-----------|-----------------|-------------------------------------|
| **Deep Blue**         | `#0066FF` | `0, 102, 255`   | String literals, hyperlinks         |
| **Sky**               | `#90E8FF` | `144, 232, 255` | Variables, escapes, underlined text |
| **Mauve**             | `#CCA5FF` | `204, 165, 255` | Classes, tags, statements, commands |
| **Teal**              | `#4AF0D1` | `74, 240, 209`  | Preprocessor, decorators, cwd       |
| **Flamingo**          | `#FF8FA1` | `255, 143, 161` | Comments, trailing whitespace, user |
| **Bright Yellow Alt** | `#FFD54A` | `255, 213, 74`  | Shell redirections (>, >>, 2>&1)    |
| **Bright Green Alt**  | `#5EFC94` | `94, 252, 148`  | Shell operators (\|, &&, \|\|)      |
| **Text High**         | `#CDD6F4` | `205, 214, 244` | High-contrast text, pager prefix    |

### UI & Neutral Colors (4)
Background and utility colors:

| Color            | Hex       | RGB             | Usage                                    |
|------------------|-----------|-----------------|------------------------------------------|
| **UI Dark**      | `#24273A` | `36, 39, 58`    | UI backgrounds, cursor line, status bars |
| **Comment Gray** | `#A6ADC8` | `166, 173, 200` | Comments, documentation                  |
| **Neutral Low**  | `#737994` | `115, 121, 148` | Dimmed elements, autosuggestions         |
| **Error BG**     | `#1A0000` | `26, 0, 0`      | Error background (subtle red tint)       |

### Terminal Bright Colors (8)
ANSI bright variants (slots 8-15):

| Color              | Hex       | RGB             | ANSI Code |
|--------------------|-----------|-----------------|-----------|
| **Bright Black**   | `#737994` | `115, 121, 148` | 8         |
| **Bright Red**     | `#FF8B8B` | `255, 139, 139` | 9         |
| **Bright Green**   | `#85F7A4` | `133, 247, 164` | 10        |
| **Bright Yellow**  | `#FFF2BC` | `255, 242, 188` | 11        |
| **Bright Blue**    | `#9CE3FF` | `156, 227, 255` | 12        |
| **Bright Magenta** | `#D9C5FF` | `217, 197, 255` | 13        |
| **Bright Cyan**    | `#ABFFE3` | `171, 255, 227` | 14        |
| **Bright White**   | `#FFFFFF` | `255, 255, 255` | 15        |

---

## 🔧 Configuration by Tool

### Starship Prompt
The 9 core colors Starship declares. It has no pink. Config: `starship/starship.toml`

- **black** = `#000000`
- **white** = `#ffffff`
- **red** = `#ff4d4d`
- **orange** = `#ffb86c`
- **yellow** = `#ffec99`
- **green** = `#44f373`
- **cyan** = `#7fffd4`
- **blue** = `#68d5ff`
- **purple** = `#c6a7ff`

### Claude Statusline
Color set in RGB format with gradient bar. Config: `claude/statusline.sh`

```bash
readonly COLOR_BLUE=$'\033[38;2;104;213;255m'     # Folder name, untracked files
readonly COLOR_CYAN=$'\033[38;2;127;255;212m'     # Fresh context zone (matches starship docker)
readonly COLOR_YELLOW=$'\033[38;2;255;236;153m'   # Git branch (normal), warm context zone
readonly COLOR_ORANGE=$'\033[38;2;255;184;108m'   # Git special states, modified files, heavy context zone
readonly COLOR_GREEN=$'\033[38;2;68;243;115m'     # Added lines, staged files / fallback model
readonly COLOR_PURPLE=$'\033[38;2;189;147;249m'   # Clock icon and the time mark in the usage bar
readonly COLOR_RED=$'\033[38;2;255;85;85m'        # Deleted lines and files, conflicts, compact! context zone
readonly COLOR_WINDOW=$'\033[38;2;166;173;200m'   # Context window (blue-grey, no other cell uses it)
readonly COLOR_EFFORT=$'\033[38;2;177;185;249m'   # Effort level (the lavender Claude Code gives inline code)
readonly COLOR_PINK=$'\033[38;2;240;166;220m'     # The voice, in a session that says its replies out loud
readonly COLOR_DIM=$'\033[38;2;108;108;108m'      # Placeholders, zero counts, leading zeros, separators after the model
readonly COLOR_DIM_BRIGHT=$'\033[38;2;170;170;170m' # Diff arrows when changes present, commits and stash after the branch, parentheses
readonly COLOR_BAR_EMPTY=$'\033[38;2;70;70;70m'     # Empty part of both bars, darker than the dim text so it stays in the background
readonly COLOR_BORDER_GRADIENT='170;170;170 70;70;70 170;170;170' # Box border, left to right: light grey, dark grey, light grey
readonly COLOR_RESET=$'\033[0m'
```

`$'…'` and not `'…'`: the former puts real ESC bytes in the variable, the latter a
literal backslash, which prints as escape text.

Five of these are the core palette in RGB, and the blue-grey `#A6ADC8` of the context
window is the extended one Bat uses for comments. Seven are the statusline's own, outside
the 28: the effort level's lavender `#B1B9F9` is the one Claude Code gives inline code,
the voice's `#F0A6DC` is the palette's pink softened so it does not pull the eye, the purple
`#BD93F9` of the clock and the usage bar's time mark and the deleted-lines red
`#FF5555` are Dracula values kept because they read better on pure black, and three
neutral greys (`#6C6C6C`, `#AAAAAA`, `#464646`) handle dim text, the empty part of both
bars and the box border. The border gradient is described below.

**Box border gradient** (left → right): `#AAAAAA` → `#464646` → `#AAAAAA`, interpolated
per column. Greys rather than colour so the frame gives shape without pulling the eye
away from the chat.

**Gradient bar colors** (green → yellow → orange → red):
- `#50FA7B` → `#F1FA8C` → `#FFB86C` → `#FF5555` (10 steps, spread over the length of the usage bar. The context bar spreads them over its zones and skips the ninth, so red starts at `compact!`)

### Bat Syntax Highlighting
Core + extended colors. Config: `bat/themes/linked-data-dark-rainbow.tmTheme`

- **Background:** `#000000` / **Foreground:** `#FFFFFF`
- **Keywords:** `#FF4D4D` (red) / **Statements:** `#CCA5FF` (mauve)
- **Functions:** `#68D5FF` (blue) / **Strings:** `#0066FF` (deep blue)
- **Types:** `#C6A7FF` (purple) / **Classes:** `#CCA5FF` (mauve)
- **Comments:** `#A6ADC8` (gray) / **Operators:** `#FF6CD4` (pink)
- **Variables:** `#90E8FF` (sky) / **Numbers:** `#FFB86C` (orange)
- **Diff Added:** `#44F373` (green) / **Modified:** `#FFB86C` (orange) / **Deleted:** `#FF4D4D` (red)

### Micro editor
Core + extended colors. Config: `micro/colorschemes/linked-data-dark-rainbow.micro`

- **Text:** `#FFFFFF` / **Background:** inherited from the terminal (no `default` background set)
- **Identifiers:** `#68D5FF` (blue) / **Classes:** `#CCA5FF` (mauve)
- **Variables:** `#90E8FF` (sky) / **Constants:** `#68D5FF` (blue)
- **Strings:** `#0066FF` (deep blue) / **Keywords:** `#FF4D4D` (red)
- **Types:** `#C6A7FF` (purple)
- **Selection:** Black text on `#C6A7FF` (purple) background
- **Line numbers:** `#68D5FF` (blue) / **Current line:** `#44F373` (green)

### Fish shell
Core + extended + alt colors. Config: `fish/conf.d/09-theme.fish`

- **Commands:** `#CCA5FF` (mauve) / **Parameters:** `#68D5FF` (blue)
- **Strings:** `#FFB86C` (orange) / **Comments:** `#FF8FA1` (flamingo)
- **Redirections:** `#FFD54A` (bright yellow alt) / **Operators:** `#5EFC94` (bright green alt)
- **Errors:** `#FF4D4D` (red) / **Selection:** `#C6A7FF` (purple) background
- **Autosuggestions:** `#737994` (neutral low) / **CWD:** `#4AF0D1` (teal)

The greeting's Homebrew reminder, in `fish/functions/brew_nudge.fish`, reuses three of
these rather than adding any: `#FFB86C` (orange) for the `▌` rule, bright black for the
body, `#7FFFD4` (cyan) for the `bm` command. `test-brew-nudge.sh` compares the two hex
values, so this pair cannot drift silently.

The separator after each command, in `fish/conf.d/99-rainbow_separator.fish`, runs through
the prompt's colours at half intensity: `#68D5FF`, `#44F373`, `#FFEC99`, `#FFB86C`,
`#7FFFD4` and `#CCA5FF`. `test-rainbow-separator.sh` checks both ends of it.

The settings link reminder, in `fish/functions/claude_settings_nudge.fish`, keeps the same
shape and changes only what tells the two apart: `#FF6CD4` (pink) for its rule instead of
orange, and 🔗 instead of 🍺. Body and command colours are the same as above, so every reminder
reads the same way. `test-claude-settings-nudge.sh` compares the pink and the cyan.

### iTerm2
All ANSI colors + UI elements. Config: `iterm/com.googlecode.iterm2.plist` (profile
`Default`, also saved as the preset "Linked Data Dark Rainbow")

**ANSI Normal (0-7):**
```
0:#000000  1:#FF4D4D  2:#44F373  3:#FFEC99
4:#68D5FF  5:#C6A7FF  6:#7FFFD4  7:#FFFFFF
```

**ANSI Bright (8-15):**
```
8:#737994  9:#FF8B8B  10:#85F7A4 11:#FFF2BC
12:#9CE3FF 13:#D9C5FF 14:#ABFFE3 15:#FFFFFF
```

**UI Elements:**
| Element | Hex | Color Name | Opacity |
|---------|-----|------------|---------|
| Background | `#000000` | Black | 100% |
| Foreground | `#FFFFFF` | White | 100% |
| Bold | `#FFFFFF` | White | 100% |
| Selection | `#C6A7FF` | Purple | 100% |
| Selected Text | `#000000` | Black | 100% |
| Cursor | `#FFFFFF` | White | 100% |
| Cursor Text | `#000000` | Black | 100% |
| Link | `#0066FF` | Deep Blue | 100% |
| Cursor Guide | `#7FFFD4` | Cyan | 25% |
| Badge | `#FF4D4D` | Red | 50% |
| Underline | `#FF6CD4` | Pink | 100% |
| Match Background | `#FFFF00` | n/a | 100% |

Match Background is pure yellow and the one UI element outside the 28-color palette,
the palette's yellow is `#FFEC99`. Changing it means editing the plist and
re-importing the profile.

**Settings:**
- ✅ Enable: "Use Selected Text Color"
- ✅ Enable: "Use Underline Color"
- ❌ Disable: "Smart Cursor Color"
- ❌ Disable: "Use Separate Colors for Light/Dark Mode"

### FZF (Fuzzy Finder)
Synchronized 256-color codes. Config: `fish/conf.d/05-fzf.fish`

```bash
--color=dark,fg:231,bg:16,fg+:231,bg+:59,hl:117,hl+:122,
        info:183,prompt:212,pointer:212,marker:84,spinner:222,header:183
```

**Color mapping:**
- `fg:231` → White / `bg:16` → Black
- `fg+:231` → White (selected) / `bg+:59` → neutral grey, outside the palette (selected bg)
- `hl:117` → Blue (highlight) / `hl+:122` → Cyan (highlight selected)
- `info:183` → Purple / `prompt:212` → Pink / `pointer:212` → Pink
- `marker:84` → Green / `spinner:222` → Orange / `header:183` → Mauve

*Note: 256-color codes are the closest matches to hex palette. Zoxide inherits these colors.*

`bg+:59` is the one exception to that note, and it is listed as a grey rather than as
UI Dark because that is what it is. Index 59 sits at cube level (1,1,1), so `#5F5F5F`:
89 units from UI Dark `#24273A` in RGB, against 18 for index `236` (`#303030`), the
nearest the 256-colour space gets. The selected row is a plain lighter grey, which
reads fine on black. Switching to `236` would bring it into the palette and is the
one change here that would alter what you see, so it is left as it is.

---

## 🎯 Design Philosophy

1. **Semantic Consistency** - Same color = same meaning across all tools
2. **High Contrast** - Optimized for dark backgrounds (#000000)
3. **Natural Color Flow** - Colors follow the visible light spectrum (Red → Orange → Yellow → Green → Cyan → Blue → Purple) with additional refined shades
4. **Visual Hierarchy** - Bright colors for important elements, muted for secondary

---

## ✅ How this is checked

`make colors-check` compares every colour Starship declares against the canon above,
confirms this file still counts 28 and that every copy of that number in this file and the
README says the same, that every hex the fish theme sets is documented here, and that the
FZF `--color` string and the statusline `COLOR_` lines quoted above are still the code's
own text. Everything else here is kept in step by hand.

**Total unique colors:** 28 (10 core + 8 extended + 4 UI + 8 bright − 2 shared: `#FFFFFF`
and `#737994`)
**Tools:** 7 (Starship, iTerm2, Bat, Micro, Fish, Claude, FZF)

### Which part of the palette each tool uses

No per-tool counts here on purpose. They used to be listed and they were wrong: the bat theme
was given as 24 colours where the file declares 17 distinct values, and fish as 25 where 13 hex
values back 30 colour settings. They disagreed because nobody could say what they counted,
colours or settings or rules, so they are gone rather than restated. The total above is the one
number worth trusting, and `make colors-check` is what keeps it honest.

- ✅ **Starship** - Core palette
- ✅ **Claude statusline** - Core palette in RGB, plus the 10-step gradient bars
- ✅ **Bat theme** - Core + extended + UI + diff
- ✅ **Micro editor** - Core + extended, across syntax groups
- ✅ **Fish shell** - Core palette plus shell-specific variants
- ✅ **iTerm2** - ANSI 0-15 plus UI elements
- ✅ **FZF** - 256-color codes synchronized with the palette

### Same meaning, same color

- **Errors** → Red `#FF4D4D`: bat, micro, fish
- **Success** → Green `#44F373`
- **Functions / identifiers** → Blue `#68D5FF`
- **Git branch** → Yellow `#FFEC99`: statusline
- **Types** → Purple `#C6A7FF` / Mauve `#CCA5FF`
- **Numbers** → Orange `#FFB86C`
- **Strings** → Deep Blue `#0066FF`, in bat and micro and iTerm2's links. A darker,
  more saturated blue that separates literal content from active code
- **Selection** → Purple `#C6A7FF` background: micro, fish, iTerm2
- **UI backgrounds** → UI Dark `#24273A`: bat and micro

A few places diverge on purpose, and are documented above where they occur: fish paints
operators soft green `#5EFC94` rather than pink, strings orange `#FFB86C` rather than
deep blue and comments flamingo `#FF8FA1`, FZF's selected background is a plain grey
`59` rather than purple, and the statusline carries two Dracula values, Claude's
lavender, a softer pink and three greys of its own.
