#!/usr/bin/env bash
################################################################################
# Tests for scripts/bin/slack-clip
#
# The header lists what Slack needs, each point learned by pasting into Slack,
# and the two converters are what keep those promises. They are loaded as a
# module and called directly, so the clipboard is never touched: osascript only
# runs from main(). The file has no .py extension, hence the explicit loader.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

SLACK_CLIP="$DOTFILES/scripts/bin/slack-clip"

clip_convert() { # to_html|to_plain, message on stdin
  python3 -I -c '
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("slack_clip", sys.argv[1])
spec = importlib.util.spec_from_loader("slack_clip", loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
sys.stdout.write(getattr(mod, sys.argv[2])(sys.stdin.read().strip()))
' "$SLACK_CLIP" "$1"
}

MESSAGE='A **bold** word, a [link](https://example.invalid/pr/1) and `code`.

- first
- second

1. one
2. two

```
raw **text**
```'

PLAIN="$(clip_convert to_plain <<<"$MESSAGE")"
HTML="$(clip_convert to_html <<<"$MESSAGE")"

it "the plain text carries no URL, or Slack would paste it and show the URL in full"
assert_not_contains "$PLAIN" "https://"

it "the plain text carries no markdown marks"
assert_not_contains "$PLAIN" "**"

it "the plain text keeps the link's words"
assert_contains "$PLAIN" "a link and code"

it "the HTML is one single <div>, since Slack joins <p> paragraphs"
assert_eq 1 "$(grep -o '<div>' <<<"$HTML" | grep -c .)"

it "and uses no <p> at all"
assert_not_contains "$HTML" "<p>"

it "bold becomes <b>"
assert_contains "$HTML" "<b>bold</b>"

it "a link becomes <a href>"
assert_contains "$HTML" '<a href="https://example.invalid/pr/1">link</a>'

it "bullets become a <ul>"
assert_contains "$HTML" "<ul><li>first</li><li>second</li></ul>"

it "numbered items become an <ol>"
assert_contains "$HTML" "<ol><li>one</li><li>two</li></ol>"

it "a fenced block becomes <pre>, with its marks left as written"
assert_contains "$HTML" "<pre>raw **text**</pre>"
