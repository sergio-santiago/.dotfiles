#!/usr/bin/env bash
################################################################################
# Tests for the links between the docs
#
# A renamed heading or a moved file breaks every link that points at it, and
# GitHub says nothing: the page opens at the top, or not at all. Each relative
# link in README.md, CLAUDE.md and docs/ has to name a file that exists and,
# after the #, a heading of that file.
#
# The anchors are computed the way GitHub does it: lowercase, spaces to dashes,
# punctuation and emoji dropped. The invisible U+FE0F that follows some emoji
# stays, which is why a link copied without it looks right and goes nowhere.
#
# External links are left out, so the suite never needs the network.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

# Prints "doc: link" for each broken link, then "N checked".
broken_links() { # root doc...
  python3 -I - "$@" <<'PYEOF'
import os, re, sys, unicodedata, urllib.parse

FENCE = re.compile(r"^```.*?^```", re.S | re.M)

def text_of(path):
    """The document without its fenced blocks, whose # lines are not headings."""
    with open(path, encoding="utf-8") as f:
        return FENCE.sub("", f.read())

def slug(title):
    title = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", title).strip().lower()
    kept = (c for c in title if c in " -_" or unicodedata.category(c)[0] in "LNM")
    return "".join(kept).replace(" ", "-")

def anchors(path):
    """A repeated heading gets -1, -2... from the second one on."""
    seen, out = {}, set()
    for title in re.findall(r"^#{1,6} +(.*)$", text_of(path), re.M):
        s = slug(title)
        out.add(f"{s}-{seen[s]}" if s in seen else s)
        seen[s] = seen.get(s, 0) + 1
    return out

root, checked = sys.argv[1], 0
for doc in sys.argv[2:]:
    path = os.path.join(root, doc)
    for link in re.findall(r"\]\(([^)\s]+)\)", text_of(path)):
        if re.match(r"[a-z]+:", link):
            continue
        checked += 1
        name, _, anchor = link.partition("#")
        target = os.path.join(os.path.dirname(path), name) if name else path
        if not os.path.exists(target) or (anchor and urllib.parse.unquote(anchor) not in anchors(target)):
            print(f"{doc}: {link}")
print(f"{checked} checked")
PYEOF
}

# ── The check itself works ──────────────────────────────────────────────────
LINKS_DIR="$(mktemp -d "$SCRATCH/links.XXXXXX")"
mkdir -p "$LINKS_DIR/docs"
cat >"$LINKS_DIR/README.md" <<'EOF2'
## ⚡ Quick start (first)
[good](#-quick-start-first) [good](docs/guide.md#same-1) [out](https://example.com/x)
[bad anchor](#quick-start) [bad file](docs/gone.md) [bad heading](docs/guide.md#in-a-fence)
EOF2
printf '# Guide\n## Same\n## Same\n```sh\n# in a fence\n```\n[up](../README.md)\n' >"$LINKS_DIR/docs/guide.md"

it "a missing file, a missing heading and a fenced comment are caught, and good links are not"
assert_eq "README.md: #quick-start|README.md: docs/gone.md|README.md: docs/guide.md#in-a-fence|6 checked" \
  "$(broken_links "$LINKS_DIR" README.md docs/guide.md | paste -sd '|' -)"

# ── This repo ───────────────────────────────────────────────────────────────
LINKED_DOCS=()
while IFS= read -r f; do LINKED_DOCS+=("$f"); done < <(git -C "$DOTFILES" ls-files README.md CLAUDE.md 'docs/*.md')
LINK_REPORT="$(broken_links "$DOTFILES" "${LINKED_DOCS[@]}")"

it "every relative link in the docs reaches a file and a heading that exist"
assert_eq "" "$(sed '$d' <<<"$LINK_REPORT" | paste -sd '|' -)"

it "the docs have links the test can read"
assert_eq 0 "$([[ "$(tail -1 <<<"$LINK_REPORT")" =~ ^[1-9][0-9]*\ checked$ ]] && echo 0 || echo 1)"
