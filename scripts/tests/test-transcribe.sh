#!/usr/bin/env bash
################################################################################
# Tests for scripts/bin/transcribe
#
# A fake ffmpeg and a fake whisper-cli that answers with fixed subtitles, so what is
# under test is what the command does with them: the paragraphs, the times, the
# subtitles and the warning about stretches Whisper made up.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

TRANSCRIBE="$DOTFILES/scripts/bin/transcribe"
TR="$(mktemp -d "$SCRATCH/transcribe.XXXXXX")"
mkdir -p "$TR/bin"
: >"$TR/model.bin"; : >"$TR/call.mp4"; echo "Acme, Nova" >"$TR/glossary.txt"

printf '#!/bin/sh\nexit 0\n' >"$TR/bin/ffmpeg"
cat >"$TR/bin/whisper-cli" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$TR_LOG"
while (($#)); do [[ "$1" == -of ]] && base="$2"; shift; done
cp "$TR_SRT" "$base.srt"
FAKE
chmod +x "$TR/bin/ffmpeg" "$TR/bin/whisper-cli"

cat >"$TR/good.srt" <<'SRT'
1
00:00:00,000 --> 00:00:02,000
 Hola a todos.

2
00:00:02,500 --> 00:00:04,000
 Empezamos.

3
00:00:09,000 --> 00:01:10,500
 Otro tema.
SRT
cat >"$TR/loop.srt" <<'SRT'
1
00:00:00,000 --> 00:00:02,000
 Hola.

2
00:00:05,000 --> 00:00:09,000
 sí sí sí sí sí sí sí sí sí sí sí sí sí
SRT

transcribe_run() { # srt args...
  local srt="$1"; shift
  env PATH="$TR/bin:$PATH" WHISPER_MODEL="$TR/model.bin" TR_LOG="$TR/log" TR_SRT="$TR/$srt.srt" \
    python3 -B "$TRANSCRIBE" "$@" 2>&1
}

it "phrases become paragraphs, split where there is a silence"
assert_eq $'Hola a todos. Empezamos.\n\nOtro tema.' "$(transcribe_run good "$TR/call.mp4")"

it "--timestamps gives one markdown line per phrase"
assert_eq $'**[00:00:00]** Hola a todos.  \n**[00:00:02]** Empezamos.  \n**[00:00:09]** Otro tema.' \
  "$(transcribe_run good "$TR/call.mp4" --timestamps | sed '$ s/ *$//')"

transcribe_run good "$TR/call.mp4" -o "$TR/out.srt" >/dev/null
it "an .srt output keeps the subtitles"
assert_contains "$(cat "$TR/out.srt")" "00:00:09,000 --> 00:01:10,500"

transcribe_run good "$TR/call.mp4" --glossary "$TR/glossary.txt" >/dev/null
it "the glossary reaches Whisper"
assert_contains "$(cat "$TR/log")" "--prompt Acme, Nova"

it "the language is Spanish unless told otherwise"
assert_contains "$(cat "$TR/log")" "-l es"

it "a stretch that repeats itself is named, with its time"
assert_contains "$(transcribe_run loop "$TR/call.mp4")" "they repeat themselves: 00:00:05"

it "a normal recording gets no such warning"
assert_not_contains "$(transcribe_run good "$TR/call.mp4")" "repeat themselves"

it "a recording that does not exist is an error"
assert_contains "$(transcribe_run good "$TR/nothere.mp4")" "does not exist"

rm "$TR/model.bin"
it "without the model it says how to install it"
assert_contains "$(transcribe_run good "$TR/call.mp4")" "Run 'voice-setup'"
