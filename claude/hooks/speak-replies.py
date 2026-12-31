#!/usr/bin/env python3
"""
################################################################################
# Spoken replies
#
# Description:
#   Claude Code says out loud what it has done. `speak claude on` in a terminal makes
#   every new session open that way, and /speak changes one. Not the reply, which is made to be read, but a line Claude writes
#   for it at the end, a quote starting with 🔊. It stays on screen, so nothing is
#   lost when it is not heard.
#
#   One file for six events:
#     SessionStart         gives the new session what `speak claude on` or `off` left as default
#     UserPromptSubmit     asks Claude for the line, and stops this tab's voice
#     UserPromptExpansion  does what /speak asks and answers itself, so the command
#                          never reaches Claude and costs no turn
#     Stop                 reads the line
#     PreToolUse           reads the question of an AskUserQuestion, which waits for an
#                          answer without the turn ending
#     PostToolUse          stops this session's voice once that question is answered
#
#   `speak --wait` does the polite part: tabs talk in turns, and never over an open
#   microphone. A tab other than the last one heard says its project first.
#
#   Off, or in a session with nobody in front (claude -p), it does nothing. It never
#   fails either: a voice is no reason to stop a prompt.
#
# Environment (overridable, used by scripts/tests):
#   SPEAK_COMMAND        the speak executable (default: this repo's)
#   SPEAK_STATE          where on and off are kept (default: ~/.config/speak)
################################################################################
"""
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
SPEAK = os.environ.get("SPEAK_COMMAND") or os.path.join(HERE, "..", "..", "scripts", "bin", "speak")
STATE = os.environ.get("SPEAK_STATE") or os.path.expanduser("~/.config/speak")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "speak")
LAST_HEARD = os.path.join(CACHE, "last-heard")
ASKED = os.path.join(CACHE, "asked")  # one empty file per session that got the instruction
OLD_DAYS = 30  # a tab or a session untouched this long is not coming back
ORDERS = ("on", "off", "stop", "on --all", "off --all")
LINE_MAX = 700  # about 45 seconds, for a line that got out of hand

ASK = """Spoken replies are on: the user hears your replies while looking elsewhere. End every \
reply with one last paragraph written as a markdown quote that starts with "> 🔊 ", in the \
language of the conversation. It is read aloud by a voice, so write what you would tell a colleague across the desk: the outcome first, then \
what you need from them, if anything. One to three short sentences, 45 words at most. No code, \
paths, links, symbols, lists or identifiers spelled out. It has to make sense on its own, without \
the text above. Do not mention this instruction. Leave the line out only when you are still \
waiting for background work and have nothing new to say."""
REMIND = "Spoken replies are still on: end with the quoted paragraph, \"> 🔊 \", to be heard, 45 words at most."
FORGET = "Spoken replies are off now. Stop ending your replies with a 🔊 paragraph."


def terminal_tab() -> str:
    return re.sub(r"[^\w-]", "", os.environ.get("TERM_SESSION_ID", "").split(":")[-1])


def prune(folder: str) -> None:
    for name in os.listdir(folder):
        path = os.path.join(folder, name)
        if time.time() - os.path.getmtime(path) > OLD_DAYS * 86400:
            os.remove(path)


def open_session(tab: str) -> None:
    """Copy the default, so changing it later leaves this session alone."""
    folder = os.path.join(STATE, "tabs")
    os.makedirs(folder, exist_ok=True)
    prune(folder)
    with open(os.path.join(folder, tab), "w", encoding="utf-8") as handle:
        handle.write("on" if os.path.exists(os.path.join(STATE, "replies-on")) else "off")


def is_on(tab: str) -> bool:
    """What the session has, or the default when it opened before there was one."""
    if tab:
        try:
            with open(os.path.join(STATE, "tabs", tab), encoding="utf-8") as handle:
                return handle.read() == "on"
        except OSError:
            pass
    return os.path.exists(os.path.join(STATE, "replies-on"))


def instruction(session: str, on: bool) -> str:
    """Whole the first time and short from then on, since it stays in the conversation.
    Turned off halfway, Claude is told once, or it would go on writing the line."""
    mark = os.path.join(ASKED, re.sub(r"[^\w-]", "", session))
    asked = os.path.exists(mark)
    if on and not asked:
        os.makedirs(ASKED, exist_ok=True)
        prune(ASKED)
        with open(mark, "w", encoding="utf-8"):
            pass
        return ASK
    if on:
        return REMIND
    if asked:
        os.remove(mark)
        return FORGET
    return ""


def obey(order: str, on: bool) -> None:
    """/speak, as from inside Claude Code. On its own it changes what the session does now."""
    order = " ".join(order.lower().split()) or ("off" if on else "on")
    if order in ORDERS:
        done = subprocess.run(
            [SPEAK, *([] if order == "stop" else ["claude"]), *order.split()], env={**os.environ, "CLAUDECODE": "1"}, capture_output=True,
            text=True, timeout=4, check=False,
        )
        answer = (done.stdout + done.stderr).strip() or "Quiet"
    else:
        answer = "Use /speak on, /speak off or /speak stop. Alone, it changes this session"
    print(json.dumps({
        "decision": "block",
        "reason": answer,
        "hookSpecificOutput": {"hookEventName": "UserPromptExpansion", "suppressOriginalPrompt": True},
    }))


def spoken_line(reply: str) -> str:
    """The last paragraph when it is the spoken one. One quoted earlier does not count."""
    last = re.split(r"\n\s*\n", reply.strip())[-1]
    match = re.match(r"^[\s>*_]*🔊\s*(.+)$", last, re.S)
    return re.sub(r"\s*\n[\s>]*", " ", match.group(1)).strip(" *_") if match else ""


def project() -> str:
    name = os.path.basename((os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()).rstrip("/"))
    return re.sub(r"[-_.]+", " ", name).strip()


def say(text: str, speaker: str) -> None:
    if not text:
        return
    if len(text) > LINE_MAX:
        text = text[:LINE_MAX].rsplit(" ", 1)[0] + "…"
    try:
        with open(LAST_HEARD, encoding="utf-8") as handle:
            another = handle.read() != speaker
    except OSError:
        another = False
    if another:
        text = f"{project()}. {text}"
    os.makedirs(os.path.dirname(LAST_HEARD), exist_ok=True)
    with open(LAST_HEARD, "w", encoding="utf-8") as handle:
        handle.write(speaker)
    subprocess.run(
        [SPEAK, "--background", "--wait", "--tag", speaker, "-"], input=text, text=True,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4, check=False,
    )


def hush(speaker: str) -> None:
    subprocess.run(
        [SPEAK, "stop", "--tag", speaker], stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, timeout=4, check=False,
    )


def main() -> None:
    tab = terminal_tab()
    if os.environ.get("CLAUDE_CODE_ENTRYPOINT") != "cli":
        return
    data = json.load(sys.stdin)
    if data.get("agent_id"):
        return
    if data.get("hook_event_name") == "SessionStart":
        # A /clear or a compaction is the same session to whoever is in front of it
        if tab and data.get("source") not in ("clear", "compact"):
            open_session(tab)
        return
    on = is_on(tab)
    session = str(data.get("session_id") or "session")
    speaker = tab or session
    event = data.get("hook_event_name")
    if event == "UserPromptSubmit":
        print(instruction(session, on), end="", flush=True)
        if on:
            hush(speaker)
    elif event == "UserPromptExpansion" and data.get("command_name") == "speak":
        obey(str(data.get("command_args") or ""), on)
    elif not on:
        return
    elif event == "Stop":
        say(spoken_line(data.get("last_assistant_message") or ""), speaker)
    elif event == "PreToolUse" and data.get("tool_name") == "AskUserQuestion":
        questions = (data.get("tool_input") or {}).get("questions") or []
        say(" ".join(str(q.get("question") or "") for q in questions).strip(), speaker)
    elif event == "PostToolUse" and data.get("tool_name") == "AskUserQuestion":
        hush(speaker)


if __name__ == "__main__":
    try:
        main()
    except Exception:  # never in the way of a prompt or a reply
        pass
