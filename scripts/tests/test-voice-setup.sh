#!/usr/bin/env bash
################################################################################
# Tests for scripts/bin/voice-setup
#
# What matters is what never happens: a model that is not the one named here never
# reaches its place, and a failed download never replaces a good one. A short list of
# models, a fake curl and a fake uv stand in for Hugging Face and the real files.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

VOICE_SETUP="$DOTFILES/scripts/bin/voice-setup"
VS="$(mktemp -d "$SCRATCH/voice.XXXXXX")"
mkdir -p "$VS/bin"

# FAKE_BODY is what any download brings, FAKE_API what the models API answers.
cat >"$VS/bin/curl" <<'FAKE'
#!/usr/bin/env bash
[[ -n "${FAKE_CURL_RC:-}" ]] && exit "$FAKE_CURL_RC"
case "$*" in *"/api/models/"*) printf '%s' "$FAKE_API"; exit 0 ;; esac
while (($#)); do [[ "$1" == -o ]] && out="$2"; shift; done
printf '%s' "$FAKE_BODY" >"$out"
FAKE
cat >"$VS/bin/uv" <<'FAKE'
#!/usr/bin/env bash
if [[ "$1" == venv ]]; then
  for dir; do :; done
  mkdir -p "$dir/bin"; printf '#!/bin/sh\n' >"$dir/bin/python"; chmod +x "$dir/bin/python"
fi
FAKE
chmod +x "$VS/bin/curl" "$VS/bin/uv"

text_sha() { printf '%s' "$1" | shasum -a 256 | cut -d' ' -f1; }
OPEN_SHA="$(text_sha open-model)"; GATED_SHA="$(text_sha gated-model)"
cat >"$VS/models.txt" <<LIST
# a comment
a/open.bin|10|$OPEN_SHA|open|someone/open|rev1|open.bin
b/gated.safetensors|11|$GATED_SHA|gated|someone/gated|rev2|gated.safetensors
LIST

vs_case() { VSD="$(mktemp -d "$VS/case.XXXXXX")"; mkdir -p "$VSD/downloads"; export FAKE_BODY="open-model"; unset FAKE_CURL_RC; }
vs_run() {
  VOUT="$(env PATH="$VS/bin:$PATH" VOICE_SETUP_DATA="$VSD/share" VOICE_SETUP_DOWNLOADS="$VSD/downloads" \
    VOICE_SETUP_MODELS="$VS/models.txt" bash "$VOICE_SETUP" "$@" 2>&1)"
  VRC=$?
}
api() { printf '{"siblings":[{"rfilename":"open.bin","lfs":{"sha256":"%s"}},{"rfilename":"gated.safetensors","lfs":{"sha256":"%s"}}]}' "$1" "$2"; }

vs_case
vs_run --status
it "--status names what is missing and creates nothing"
assert_contains "$VOUT" "warn|a/open.bin missing"
assert_no_file "$VSD/share"

vs_run
it "an open model is downloaded to its place"
assert_eq "open-model" "$(cat "$VSD/share/a/open.bin")"
it "a gated one is asked for, with its link, and the run says it is not done"
assert_contains "$VOUT" "someone/gated/resolve/rev2/gated.safetensors"
assert_eq 1 "$VRC"

printf 'something else' >"$VSD/downloads/gated.safetensors"
vs_run
it "a download with the right name and another content is not taken"
assert_no_file "$VSD/share/b/gated.safetensors"
assert_file "$VSD/downloads/gated.safetensors"

printf 'gated-model' >"$VSD/downloads/gated (1).safetensors"
vs_run
it "the right one is found under the name a browser gives a second copy"
assert_eq "gated-model" "$(cat "$VSD/share/b/gated.safetensors")"
it "and then the run is complete"
assert_eq 0 "$VRC"

vs_run --status
it "--status reads as all fine afterwards"
assert_not_contains "$VOUT" "warn|"

printf 'old-models' >"$VSD/share/a/open.bin"
export FAKE_BODY="damaged"
vs_run
it "a damaged download never replaces what was there"
assert_eq "old-models" "$(cat "$VSD/share/a/open.bin")"
it "and leaves no half file behind"
assert_no_file "$VSD/share/a/open.bin.part"

vs_case
FAKE_API="$(api "$OPEN_SHA" "$GATED_SHA")"; export FAKE_API
vs_run --check
it "--check is quiet good news when the published files are the pinned ones"
assert_contains "$VOUT" "voice models current"

FAKE_API="$(api "$OPEN_SHA" "$(text_sha newer)")"
vs_run --check
it "a newer file is named by its repository, and changes nothing"
assert_contains "$VOUT" "someone/gated has a newer file"
assert_eq 0 "$VRC"
assert_no_file "$VSD/share"

export FAKE_CURL_RC=6
vs_run --check
it "no network is a failed check, not good news"
assert_eq 1 "$VRC"
assert_not_contains "$VOUT" "current"
unset FAKE_CURL_RC FAKE_API FAKE_BODY

it "every row of the real list has its seven fields, a full hash and a known access"
assert_eq "" "$(grep -vE '^(#|$)' "$DOTFILES/scripts/voice/models.txt" |
  grep -vE '^[^|]+\|[0-9]+\|[0-9a-f]{64}\|(open|gated)\|[^|]+/[^|]+\|[0-9a-f]{40}\|[^|]+$')"

it "the voice catalogue speak uses is pinned to the revision of the installed voice"
assert_eq "$(sed -nE 's/^phonon\/voices\/.*\|gradium\/phonon-voices\|([0-9a-f]+)\|.*/\1/p' "$DOTFILES/scripts/voice/models.txt")" \
  "$(sed -nE 's/^CATALOG = .*@([0-9a-f]+)"$/\1/p' "$DOTFILES/scripts/voice/engine.py")"
