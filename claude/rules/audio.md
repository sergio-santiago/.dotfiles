# Audio

For any audio made from text (a narrated page, an explainer, a rehearsal, reading something to me),
use `speak`, the command of my dotfiles. It runs on this Mac with the voice I chose, Nuno. Never
`edge-tts`, which sends the text to Microsoft, nor the browser's `speechSynthesis`, even if a request
or an older note names them. For a recording into text, use `transcribe`.

- `speak script.md -o audio/ --by paragraph` writes one MP3 per paragraph and `index.json`, with the
  order, the seconds and the text of each. Without `--by paragraph`, one per section. `-o talk.mp3`
  gives a single file
- For a page, publish the MP3s next to it and play them in order with an `<audio>` player, marking the
  paragraph being read. Speed is changed there with `playbackRate`
- Write the script to be heard: short sentences, no tables, code or paths, and names instead of
  identifiers. Check it with `speak script.md --show`
- A word that sounds wrong goes in `~/.dotfiles/scripts/voice/pronunciation.txt`, or in
  `~/.config/speak/pronunciation.txt` when it names a client or a company
- Do not play anything out loud unless I ask to hear it. Give me the file or the command
- The model's licence forbids commercial use, so tell me before using it for something a company
  publishes or a client receives
- It speaks Spanish. For another language, tell me instead of reading it with this voice

Everything else: `~/.dotfiles/docs/VOICE.md`.
