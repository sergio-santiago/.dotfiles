# 🔊 Voice: text to speech and back

Two commands, both on this Mac and offline once installed. No account, key or quota to use them.

| Command | Direction | Runs on |
|---------|-----------|---------|
| `speak` | text to voice | [Phonon 40M](https://huggingface.co/gradium/phonon-40m-es) in Spanish, with the voice Nuno |
| `transcribe` | audio or video to text | [whisper.cpp](https://github.com/ggml-org/whisper.cpp) with the `large-v3-turbo` model |

They are commands on the `PATH` and not fish aliases, because an alias only exists in an interactive
fish. Scripts, Claude Code and other repositories call these two, and nothing here knows about them.

## speak

```bash
speak "Ya está arreglado"           # say it
speak notes.md                      # say a file
speak stop                          # be quiet now
speak notes.md -o talk.mp3          # one audio file
speak notes.md -o audio/            # one MP3 per section, plus index.json
speak notes.md -o audio/ --by paragraph
speak notes.md --show               # what would be read, without a sound
```

It takes markdown. Code blocks, tables and emoji are left out, links keep their words, and a path is
read by its last name. A text written to be heard still sounds better than one written to be read.

Only one voice talks at a time: a new `speak` stops the one before. `--background` returns at once,
and `--wait` waits for its turn and keeps quiet while a microphone is open.
`--voice Marcos` uses another voice from [Phonon's catalogue](https://huggingface.co/gradium/phonon-voices),
downloaded the first time.

`index.json` lists each file with its title, seconds and text, for a page that plays them in order and
highlights what is being read.

`speak claude on` and `off` decide whether new Claude Code sessions say their replies out loud, and `/speak` changes one: see
[Spoken replies](CLAUDE-CODE.md#spoken-replies).

### When a word sounds wrong

Add it to `scripts/voice/pronunciation.txt`, written as it sounds: `CLI = ce ele i`. A name that should
not be in a public repo goes in `~/.config/speak/pronunciation.txt`, same format.

## transcribe

```bash
transcribe call.mp4                      # print the text
transcribe call.mp4 -o call.md --timestamps
transcribe call.mp4 -o call.srt          # subtitles
transcribe call.mp4 --glossary names.txt # names Whisper should write well
```

Spanish by default, `--lang auto` or `--lang en` for the rest. Whisper sometimes repeats itself over a
silence, so those stretches are named at the end to be checked. It does not tell who is speaking.

## The models

`make voice-setup` installs them in `~/.local/share`. They are not in this repo: it is public, GitHub
refuses files over 100 MB, and Phonon asks each person to accept its licence.
`scripts/voice/models.txt` holds what the repo needs to bring them back: where each file comes from,
its exact version and its hash.

| Model | Size | How it arrives |
|-------|------|----------------|
| Whisper `large-v3-turbo` | 1.6 GB | downloaded by `voice-setup` |
| Nuno's voice | 0.3 MB | downloaded by `voice-setup` |
| Phonon 40M, Spanish | 122 MB | by hand, with a free Hugging Face account |

For the last one, `voice-setup` prints the links. Accept the terms, download the three files and run
it again: it finds them in `~/Downloads`, checks them and moves them to their place. Keep a private
copy of `~/.local/share/phonon` too, in case the model is ever withdrawn.

**Phonon's licence is CC BY-NC 4.0: no commercial use.** Fine for personal listening and study, not for
anything a company publishes or sells. The voices and the program that runs them are Apache 2.0.

### Updates

Nothing updates on its own, so a voice never changes from one day to the next. `bm` says when one of
these files has a newer version. A better model with another name is not something it can notice.

To change one, listen first: save the same text with the old and the new model, and compare. If the new
one wins, put its size, hash and revision in `models.txt` and run `make voice-setup`. The program that
runs Phonon, `ptts`, is pinned in `requirements.txt` with its hashes, and only needs to move when a new
model asks for it.

## Why these two

Chosen in December 2026 for Spanish from Spain on an M3 Pro, free and offline.

| Option | Outcome |
|--------|---------|
| Phonon 40M | chosen by ear. Loads in 0.2 s and makes 9 s of audio in about as long |
| Kokoro, Piper | used here before, and robotic in Spanish |
| Qwen3-TTS, Castilian version | needs a recorded voice to copy, and about real time on this Mac by estimate |
| Fish Drama 3 | over 22 GB of memory |
| `edge-tts` | sounds good, but sends the text to Microsoft |
| ElevenLabs | the best in blind tests, and paid |

Long texts go to Phonon a few sentences at a time. Given 2,000 characters at once, some sentences were
missing from the transcription. In short parts, a script of 161 words came back whole.
