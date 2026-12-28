# Messages to send, and the clipboard

## Messages for Slack (or any chat)

When I ask for a message to send, show it, then copy it with `slack-clip` (in `~/.local/bin`)
without being asked, so it pastes with its formatting. Write it once in simple markdown and pipe
it in: `slack-clip <<'EOF' ... EOF`. The script's header lists what it supports.

Write it in the language of the conversation it goes into (the thread, channel or person), not
the language of this session. If that is not known, ask or use the one I used to describe it.

Match the format to the kind of message:

- **A reply in a conversation** (answering someone, a question, a thank-you, a quick heads-up):
  short, plain and conversational. No headers, no bullet lists, no emoji decoration.
  A link or a bold word only if it helps.
- **A structured update** (a written daily or standup, a status report, a summary of several
  items, an announcement, a handover): make it easy to scan. One idea per line or bullet, an emoji
  at the start of a line when it works as a label (✅ done, 🎯 today, 🚧 blockers), bold for the key
  word of each item, code formatting for commands and identifiers.

When unsure, lean towards the plain one. Formatting earns its place by making the message faster
to read, never as decoration.

In either kind, anything that has a URL (a task, a PR, an issue, a doc, a dashboard) is linked
with a short, readable text, never a bare URL. For PRs, the conventional-commit prefix of their
title reads well as the link text (`fix: date format in the invoice PDF`).

## Other text to paste

Copy it without being asked, with the command that fits where it goes:

- **An editor with formatting that does not read markdown** (a form or a web tool): `slack-clip`.
  It has no headings, use a bold line instead
- **A place that reads markdown** (Linear, GitHub), a command, or a prompt to open the next
  session: `pbcopy`. Show the prompt too
