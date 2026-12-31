# 🔊 Voice: Claude Code out loud, speak and transcribe

Everything about voice in one place. It all runs on this Mac and offline once installed, with no
account, key or quota to use it.

| Piece | What it is for |
|-------|----------------|
| [Spoken replies](#claude-code-out-loud) | each Claude Code session says what it has done and what it needs |
| [`speak`](#speak) | read any text out loud, or turn it into MP3 files |
| [`transcribe`](#transcribe) | turn a video or an audio into text |
| [`voice-setup`](#the-models) | install the two models behind them |

`speak` runs [Phonon 40M](https://huggingface.co/gradium/phonon-40m-es) in Spanish, with the voice Nuno.
`transcribe` runs [whisper.cpp](https://github.com/ggml-org/whisper.cpp) with the `large-v3-turbo` model.

They are commands on the `PATH` and not fish aliases, because an alias only exists in an interactive
fish. Scripts, Claude Code and other repositories call them, and nothing here knows about those.

## Quick reference

| I want to | Do this |
|-----------|---------|
| have new sessions talk, or not | `speak claude on`, `speak claude off` in a terminal |
| change the ones already open too | the same with `--all` |
| know which of the two it is | `speak claude` |
| change only this session | `/speak` in Claude Code, or `/speak on`, `/speak off` |
| skip what is being said | Ctrl+Q in Claude Code, in any tab. Also `/shh`, or `speak skip` in a terminal |
| silence it and forget the ones waiting | `speak stop` in a terminal, `/speak stop` in Claude Code |
| hear a text or a file | `speak "text"`, `speak notes.md` |
| make audio files | `speak notes.md -o audio/` |
| get the text of a video or an audio | `transcribe call.mp4` |

## Claude Code out loud

Dictating a prompt is quick and reading the answer is not. With the voice on, a session says out loud
what it has done and what it needs, while the code and the tables stay on screen. Off by default on a new
machine.

### What is heard

- **The end of a reply.** Not the reply, which is made to be read, but a short paragraph that Claude writes
  for the ear and shows as a quote marked with 🔊. It starts with the topic in bold: what that session is
  working on now, in two or three words.
- **A question with options**, since the session waits for the answer.
- **A request for permission.** For the [cards](CLAUDE-CODE.md#the-cards) of git and GitHub: how far the
  action reaches, what it is and what changes with it. "Permiso remoto: abrir una PR. Ahora el aviso trae
  también el comentario." If the card has a serious alert, that too. The rest get a short sentence.

What changes comes from the description Claude writes for the command, or from the summary of the PR, where
it looks for the sentence that says what is new ("Ahora..."). Task codes, PR numbers, branches with a code
and anything in English are left out.

`claude -p` never talks, and a subagent only to ask for permission.

### On and off

`speak claude on` and `off` decide how the sessions opened from then on start, and leave the open ones
alone. They are for a terminal: if Claude runs them inside a session, only that one changes. `/speak`
changes one session. It keeps its choice after a `/clear`, and a new session in the same
tab starts from the default again. A hook answers `/speak` and `/shh`, so they cost no turn.

The status line shows it after the model: a person talking, in pink when the session talks and crossed
out in grey when it does not. The voice changes at once and the icon with the next redraw, a minute at
most: Claude Code does not redraw it after a command, and doing it more often is not worth what
`git status` costs in a big repo.

### Several sessions, one voice

There can be five sessions and only one pair of ears, so they take turns:

```mermaid
flowchart LR
    reply["🔊 Claude finishes,<br/>asks or needs permission"] --> line["In line<br/>questions first"]
    line --> free{"Free?"}
    free -->|"yes"| said["Said"]
    free -->|"not yet"| line
    said -->|"you dictate"| other{"Message for<br/>that session?"}
    other -->|"no"| line
    other -->|"yes"| gone["Forgotten"]
    gone ~~~ gap["....."]
    classDef hidden fill:none,stroke:none,color:transparent
    class gap hidden
```

- **It starts** when nobody has been talking for 1 second, no program has a microphone open, no key was
  pressed for 3 seconds and, after a dictation, its message was sent or 10 seconds went by. So it is quiet
  while you dictate or write in any tab, and during a call.
- **Questions and permissions go first**, because their session is stopped. The rest go by order of arrival.
- **It says who it is** first, the topic and the project, and stops for 1 second: "Voz de Claude, en dotfiles."
  Only when the last voice was another session's, when the topic has changed, when nobody has talked for
  10 minutes, or when a text is said again. In a conversation with one session it goes straight to the point.
  The project is the repo's name, also from a worktree.
- **Dictating cuts it**, in any tab. If the message was for another session, the one cut is said again from
  the beginning, unless two thirds of it were heard or it was cut 3 times.
- **It is forgotten** when its session gets a message, when the question or the permission is answered, when
  the same session has something newer to say, or after 3 minutes of waiting. It is always written in its tab.

Typing alone never cuts it. Ctrl+Q with nobody talking forgets the ones waiting. While a card or a question is on screen Claude Code runs no commands, so Ctrl+Q
does nothing there and the voice stops with the answer. Ctrl+Q from another tab does work.

Claude Code tells that a permission was given only when the command ends. With one that takes minutes, the
request can still be heard after the yes, if it was waiting for its turn.

macOS answers whether a program has the microphone open, and how long ago a key was pressed but not which.
Nothing is recorded and no permission is needed.

## speak

```bash
speak "Ya está arreglado"           # say it
speak notes.md                      # say a file
speak stop                          # be quiet now
speak skip                          # only the one talking, the next one follows
speak notes.md -o talk.mp3          # one audio file
speak notes.md -o audio/            # one MP3 per section, plus index.json
speak notes.md -o audio/ --by paragraph
speak notes.md --show               # what would be read, without a sound
```

It takes markdown. Code blocks, tables and emoji are left out, links keep their words, and a path is
read by its last name. A text written to be heard still sounds better than one written to be read.

A `speak` by hand takes the place of the one talking. `--background` returns at once, and `--wait`
stands in the [line](#several-sessions-one-voice).
`--voice Marcos` uses another voice from [Phonon's catalogue](https://huggingface.co/gradium/phonon-voices),
downloaded the first time.

`index.json` lists each file with its title, seconds and text, for a page that plays them in order and
highlights what is being read.

### When a word sounds wrong

Add it to `scripts/voice/pronunciation.txt`, written as it sounds: `CLI = ce ele i`. A name that should
not be in a public repo goes in `~/.config/speak/pronunciation.txt`, same format. The day that file exists, add
it to `scripts/private-files.sh`, or it will not be in the [private copy](PRIVATE.md).

## transcribe

```bash
transcribe call.mp4                      # print the text
transcribe call.mp4 -o call.md --timestamps
transcribe call.mp4 -o call.srt          # subtitles
transcribe call.mp4 --glossary names.txt # names Whisper should write well
```

It takes any video or audio that `ffmpeg` opens (MP4, MOV, MKV, WebM, M4A, MP3...) and uses its first audio
track. Spanish by default, `--lang auto` or `--lang en` for the rest. Whisper sometimes repeats itself over a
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
anything a company publishes or sells. Whether hearing your own replies while working for one counts is not
spelled out. The voices and the program that runs them are Apache 2.0.

### Updates

Nothing updates on its own, so a voice never changes from one day to the next. `bm` says when one of
the models has a newer version. A better model with another name is not something it can notice.

To change one, listen first. Copy `~/.local/share/phonon` to another folder, put the new files there, and
make the same text with both:

```bash
speak sample.md -o old.mp3
SPEAK_HOME=/path/to/the/copy speak sample.md -o new.mp3
```

If the new one wins, put its size, hash and revision in `models.txt` and run `make voice-setup`. The program that
runs Phonon, `ptts`, is pinned in `requirements.txt` with its hashes, and only needs to move when a new
model asks for it.

Another voice is heard with `speak sample.md --voice Marcos`. To keep it, change the default of `--voice` in
`scripts/bin/speak` and the row of the voice in `models.txt`.

## Where each part lives

| File | Its job |
|------|---------|
| `scripts/bin/speak` | the command: cleans the text, keeps the line and plays. The rules and their seconds are at the top |
| `scripts/voice/engine.py` | the part that runs Phonon, with a Python environment of its own |
| `scripts/voice/pronunciation.txt` | how to say the words that sound wrong |
| `scripts/voice/models.txt`, `requirements.txt` | the exact models and packages |
| `scripts/bin/transcribe` | recordings to text |
| `scripts/bin/voice-setup` | installs and checks the models |
| `claude/hooks/speak-replies.py` | asks Claude for the 🔊 paragraph and decides what is said |
| `claude/hooks/guard_cards.py` | writes the words of each permission card |
| `claude/skills/speak`, `claude/skills/shh` | the two commands of Claude Code |
| `claude/keybindings.json` | Ctrl+Q |
| `claude/rules/audio.md` | tells Claude to use `speak` for any audio, in every project |

The hook runs on nine events of Claude Code, and its header says what it does in each. The seconds of every
wait are constants at the top of `scripts/bin/speak`: after changing one, `test-speak.sh` fails until this
page and the header of the script say the same.

Outside the repo: `~/.config/speak` holds the default, each tab's choice and the private pronunciations,
`~/.cache/speak` what only matters now (the line, the last voice heard, each session's topic and what it is
asking), and `~/.local/share/phonon` the model.

## When something fails

| Symptom | Look at |
|---------|---------|
| nothing is heard | `speak "hola"`. If that works, `speak claude` and the icon of the status line |
| `the voice is not installed` | `make voice-setup` |
| `speak "hola"` works and the sessions are silent | `speak --wait "hola"`, which waits in the line like they do |
| it never starts to talk | a program with the microphone open keeps it waiting: look for the orange dot of the menu bar |
| `/speak`, `/shh` or Ctrl+Q do not exist | `make link`, and open a new session |
| Claude writes no 🔊 paragraph | the session was opened with the voice off, or before the hook was there. `/speak on` |
| a word sounds wrong | [the pronunciation list](#when-a-word-sounds-wrong) |

`make doctor` says whether the models are in place.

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
