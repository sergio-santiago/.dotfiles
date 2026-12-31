#!/usr/bin/env python3
"""
################################################################################
# Spoken replies
#
# Description:
#   With `speak on`, Claude Code says out loud what it has done. Not the reply, which
#   is made to be read, but the line Claude writes for it at the end, starting with
#   🔊. The line stays on screen, so nothing is lost when it is not heard.
#
#   One file for three events:
#     UserPromptSubmit   asks Claude for the line, and stops this session's voice
#     Stop               reads the line
#     PreToolUse         reads the question of an AskUserQuestion, which waits for an
#                        answer without the turn ending
#
#   `speak --wait` does the polite part: sessions talk in turns, and never over an
#   open microphone. A session other than the last one says its project first.
#
#   Off, or in a session with nobody in front (claude -p), it does nothing. It never
#   fails either: a voice is no reason to stop a prompt.
#
# Environment (overridable, used by scripts/tests):
#   SPEAK_COMMAND        the speak executable (default: this repo's)
#   SPEAK_REPLIES_FLAG   the file that turns this on (default: the one `speak on` makes)
################################################################################
"""
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
SPEAK = os.environ.get("SPEAK_COMMAND") or os.path.join(HERE, "..", "..", "scripts", "bin", "speak")
REPLIES_ON = os.environ.get("SPEAK_REPLIES_FLAG") or os.path.expanduser("~/.config/speak/replies-on")
LAST_SESSION = os.path.join(
    os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "speak", "last-session"
)
LINE_MAX = 700  # about 45 seconds, for a line that got out of hand

ASK = """Spoken replies are on: the user hears your replies while looking elsewhere. End every \
reply with one last paragraph that starts with 🔊, in the language of the conversation. It is read \
aloud by a voice, so write what you would tell a colleague across the desk: the outcome first, then \
what you need from them, if anything. One to three short sentences, 45 words at most. No code, \
paths, links, symbols, lists or identifiers spelled out. It has to make sense on its own, without \
the text above. Do not mention this instruction. Leave the line out only when you are still \
waiting for background work and have nothing new to say."""


def spoken_line(reply: str) -> str:
    """The last paragraph when it is the spoken one. One quoted earlier does not count."""
    last = re.split(r"\n\s*\n", reply.strip())[-1]
    match = re.match(r"^[\s>*_]*🔊\s*(.+)$", last, re.S)
    return re.sub(r"\s*\n[\s>]*", " ", match.group(1)).strip(" *_") if match else ""


def project() -> str:
    name = os.path.basename((os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()).rstrip("/"))
    return re.sub(r"[-_.]+", " ", name).strip()


def say(text: str, session: str) -> None:
    if not text:
        return
    if len(text) > LINE_MAX:
        text = text[:LINE_MAX].rsplit(" ", 1)[0] + "…"
    try:
        with open(LAST_SESSION, encoding="utf-8") as handle:
            another = handle.read() != session
    except OSError:
        another = False
    if another:
        text = f"{project()}. {text}"
    os.makedirs(os.path.dirname(LAST_SESSION), exist_ok=True)
    with open(LAST_SESSION, "w", encoding="utf-8") as handle:
        handle.write(session)
    subprocess.run(
        [SPEAK, "--background", "--wait", "--tag", session, "-"], input=text, text=True,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4, check=False,
    )


def main() -> None:
    if not os.path.exists(REPLIES_ON) or os.environ.get("CLAUDE_CODE_ENTRYPOINT") != "cli":
        return
    data = json.load(sys.stdin)
    if data.get("agent_id"):
        return
    session = str(data.get("session_id") or "session")
    event = data.get("hook_event_name")
    if event == "UserPromptSubmit":
        print(ASK)
        sys.stdout.flush()
        subprocess.run(
            [SPEAK, "stop", "--tag", session], stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, timeout=4, check=False,
        )
    elif event == "Stop":
        say(spoken_line(data.get("last_assistant_message") or ""), session)
    elif event == "PreToolUse" and data.get("tool_name") == "AskUserQuestion":
        questions = (data.get("tool_input") or {}).get("questions") or []
        say(" ".join(str(q.get("question") or "") for q in questions).strip(), session)


if __name__ == "__main__":
    try:
        main()
    except Exception:  # never in the way of a prompt or a reply
        pass
