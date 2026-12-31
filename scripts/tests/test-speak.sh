#!/usr/bin/env bash
################################################################################
# Tests for scripts/bin/speak
#
# Two halves. What is read is checked with --show, which needs no model: markdown
# in, words out. How it is played and written is checked with a fake engine that
# makes a silent WAV per item, a fake player and a fake ffmpeg, so the suite makes
# no sound and works on a machine without the voice installed.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

SPEAK="$DOTFILES/scripts/bin/speak"
SP="$(mktemp -d "$SCRATCH/speak.XXXXXX")"
mkdir -p "$SP/bin" "$SP/voice/venv/bin" "$SP/home/.config/speak"
: >"$SP/voice/model.safetensors"

cat >"$SP/voice/venv/bin/python" <<'FAKE'
#!/usr/bin/env python3
import json, os, sys, wave
job = json.load(sys.stdin)
with open(os.environ["SPEAK_LOG"], "a") as log:
    for item in job["items"]:
        log.write(job["voice"] + "|" + " / ".join(text for text, _ in item["parts"]) + "\n")
for item in job["items"]:
    with wave.open(item["path"], "wb") as out:
        out.setnchannels(1); out.setsampwidth(2); out.setframerate(8000)
        out.writeframes(b"\0\0" * 8000)
    print(json.dumps({"path": item["path"], "seconds": 1.0}), flush=True)
FAKE
# shellcheck disable=SC2016  # expanded by the fake, not here
printf '#!/bin/sh\necho played >>"$SPEAK_LOG"\nexec sleep "${SPEAK_FAKE_SLEEP:-0}"\n' >"$SP/bin/player"
cat >"$SP/bin/ffmpeg" <<'FAKE'
#!/usr/bin/env bash
while (($# > 1)); do [[ "$1" == -i ]] && in="$2"; shift; done
cp "$in" "$1"
FAKE
chmod +x "$SP/voice/venv/bin/python" "$SP/bin/player" "$SP/bin/ffmpeg"

speak_run() { # args..., stdin passes through
  env HOME="$SP/home" XDG_CACHE_HOME="$SP/cache" PATH="$SP/bin:$PATH" SPEAK_HOME="$SP/voice" CLAUDECODE="" \
    SPEAK_PLAYER="$SP/bin/player" SPEAK_LOG="$SP/log" python3 -B "$SPEAK" "$@" 2>&1
}
show() { speak_run --show - <<<"$1"; }

# ── What is read ────────────────────────────────────────────────────────────
it "code blocks are left out"
assert_eq "Antes. Después." "$(show $'Antes.\n\n```sh\nrm -rf x\n```\n\nDespués.' | tr -s '\n' ' ' | sed 's/ $//')"

it "so is a block left open, with everything after it"
assert_eq "Antes." "$(show $'Antes.\n\n~~~\ncode')"

it "tables are left out"
assert_eq "Fin." "$(show $'| a | b |\n|---|---|\n| 1 | 2 |\n\nFin.')"

it "a link keeps its words and loses its address"
assert_eq "Mira la guía." "$(show 'Mira [la guía](https://example.invalid/x).')"

it "a bare address is not spelled out"
assert_eq "Está en un enlace." "$(show 'Está en https://example.invalid/a/b.')"

it "marks and emoji are not read"
assert_eq "Muy importante ahora." "$(show '**Muy** _importante_ 🎉 `ahora`.')"

it "a path is read by its last name"
assert_eq "Abre colors check y config." "$(show 'Abre `scripts/colors-check.sh` y ~/.ssh/config.')"

it "a date and an either-or are not taken for paths"
assert_eq "El 31/12/2026 y/o 24/7." "$(show 'El 31/12/2026 y/o 24/7.')"

it "titles and list items end in a full stop, so they do not run together"
assert_eq "Título. Uno. Dos." "$(show $'# Título\n- Uno\n2. Dos' | tr -s '\n' ' ' | sed 's/ $//')"

it "a word in the pronunciation list is written as it sounds"
assert_eq "La ce ele i." "$(show 'La CLI.')"

it "case counts when the word has capitals"
assert_eq "La cli." "$(show 'La cli.')"

it "and part of a longer word is left alone"
assert_eq "CLIENTE." "$(show 'CLIENTE.')"

echo 'Acme = ácme' >"$SP/home/.config/speak/pronunciation.txt"
it "the private list outside the repo is read too"
assert_eq "Hola ácme." "$(show 'Hola Acme.')"

it "a version has its points said"
assert_eq "La 3 punto 7 punto 11." "$(show 'La 3.7.11.')"

it "a number with thousands separators does not"
assert_eq "Son 1.234.567 filas." "$(show 'Son 1.234.567 filas.')"

it "every line of the pronunciation list has a word and a sound"
assert_eq "" "$(grep -vE '^(#|$)' "$DOTFILES/scripts/voice/pronunciation.txt" | grep -vE '^[^=]*[^= ] = [^= ].*$')"

# ── Playing ─────────────────────────────────────────────────────────────────
: >"$SP/log"
speak_run "Hola." >/dev/null
it "a text is spoken with Nuno and played"
assert_eq "nuno|Hola. played" "$(tr '\n' ' ' <"$SP/log" | sed 's/ $//')"

: >"$SP/log"
speak_run "$(for n in {1..40}; do printf 'Esta es la frase número %s del texto. ' "$n"; done)" >/dev/null
it "a long text reaches the model in short parts, or it skips sentences"
assert_eq 0 "$(grep '^nuno' "$SP/log" | awk 'length > 290' | grep -c .)"
it "and no sentence is lost on the way"
assert_eq 40 "$(grep -o 'frase número' "$SP/log" | grep -c .)"

it "a file that does not exist is an error, not a text to read"
assert_contains "$(speak_run nothere.md)" "does not exist"

it "a text with nothing to say is an error"
assert_contains "$(speak_run --show - <<<$'```\ncode\n```')" "nothing to say"

it "stop with nothing playing says so"
assert_contains "$(speak_run stop)" "nothing was playing"

wait_for() { # seconds command...
  local tries=$(($1 * 20)); shift
  while ((tries--)); do "$@" && return 0; sleep 0.05; done
  return 1
}
played() { [[ "$(grep -c played "$SP/log")" -ge "$1" ]]; }
quiet() { [[ -z "$(ls "$SP/cache/speak/running" 2>/dev/null)" ]]; }
export SPEAK_MIC_FILE="$SP/mic"

: >"$SP/log"
SPEAK_FAKE_SLEEP=30 speak_run --background "Uno." >/dev/null
it "--background returns while it is still talking"
if wait_for 10 played 1 && ! quiet; then _ok; else _bad "it was not playing"; fi
SPEAK_FAKE_SLEEP=30 speak_run --background --wait --tag b "Dos." >/dev/null
sleep 0.6
it "one that waits does not talk over the one talking"
assert_eq 1 "$(grep -c played "$SP/log")"
speak_run stop --tag b >/dev/null
sleep 0.4
it "stop --tag ends only that one"
assert_eq 1 "$(find "$SP/cache/speak/running" -type f | grep -c .)"
speak_run stop >/dev/null
it "stop makes everything be quiet and leaves nothing behind"
if wait_for 10 quiet; then _ok; else _bad "still running after stop"; fi

: >"$SP/log"; : >"$SPEAK_MIC_FILE"
SPEAK_FAKE_SLEEP=30 speak_run --background --wait "Hola." >/dev/null
sleep 0.6
it "nothing is said while a microphone is open"
assert_eq 0 "$(grep -c played "$SP/log")"
rm "$SPEAK_MIC_FILE"
it "and it is said once it closes"
if wait_for 10 played 1; then _ok; else _bad "it never spoke"; fi
: >"$SPEAK_MIC_FILE"
it "a microphone that opens halfway cuts it"
if wait_for 10 quiet; then _ok; else _bad "it went on talking"; fi
: >"$SP/log"
speak_run "Esto lo pido yo." >/dev/null
it "what is asked for by hand is said anyway"
assert_eq 1 "$(grep -c played "$SP/log")"
rm "$SPEAK_MIC_FILE"

mkdir -p "$SP/cache/speak/running"; : >"$SP/cache/speak/running/$$"
it "stop never kills a process that is not speak, even with its number on file"
assert_contains "$(speak_run stop)" "nothing was playing"

speak_run claude on >/dev/null
it "claude on leaves the mark the Claude Code hook looks for"
assert_file "$SP/home/.config/speak/replies-on"
it "claude alone says how new sessions open"
assert_contains "$(speak_run claude)" "sessions talk"
it "and on by itself is a word like any other"
assert_eq "on." "$(speak_run --show on)"
speak_run claude off >/dev/null
it "claude off removes the mark"
assert_no_file "$SP/home/.config/speak/replies-on"
unset SPEAK_MIC_FILE

# ── Files ───────────────────────────────────────────────────────────────────
printf '# Primera sección\n\nUno.\n\nDos.\n\n## Qué cambia\n\nTres CLI.\n' >"$SP/guion.md"
speak_run "$SP/guion.md" -o "$SP/out/" >/dev/null
it "a folder gets one numbered MP3 per section"
assert_eq "01-primera-seccion.mp3 02-que-cambia.mp3 index.json" "$(cd "$SP/out" && echo *)"
it "and an index with the title and the length of each"
assert_eq "Primera sección 1 Qué cambia 1" "$(jq -r '.[] | .title, (.seconds | floor)' "$SP/out/index.json" | tr '\n' ' ' | sed 's/ $//')"
it "whose text is the original, not the respelled one"
assert_contains "$(jq -r '.[1].text' "$SP/out/index.json")" "Tres CLI."

speak_run "$SP/guion.md" -o "$SP/par" --by paragraph >/dev/null
it "--by paragraph makes one file per paragraph, titles included"
assert_eq 5 "$(jq length "$SP/par/index.json")"

speak_run "$SP/guion.md" -o "$SP/one.mp3" >/dev/null
it "an .mp3 name gets everything in one file"
assert_file "$SP/one.mp3"

rm "$SP/voice/model.safetensors"
it "without the model it says how to install it"
assert_contains "$(speak_run Hola)" "Run 'voice-setup'"
