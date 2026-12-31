#!/usr/bin/env python3
################################################################################
# Claude Code: a clear question before the actions that matter (PreToolUse hook)
#
# Description:
#   A closed list of git and gh actions always asks, with a card on top of the
#   command that says what it does, where, and the text or files it carries. This
#   file decides, and guard_cards.py draws.
#
#     ask    the action comes alone and literal, so the card can say all of it
#     deny   it comes mixed with other steps, or behind a variable. The command
#            goes back to Claude with how to send it, and the user sees nothing
#     -      anything else. The normal rules and auto mode decide
#
#   Local actions (commit, rebase, branch -D, clean) are free in temporary folders,
#   and in a repository with `git config claude.askLocal false`. So is a push to
#   a folder of this computer.
#
#   It never judges whether a command is harmless. An earlier version did, for
#   every rm and every spelling, and grew to 629 lines without getting it right.
#   So an odd case is not a reason to add a pattern: Claude writes it simpler.
#
#   Not seen: an action inside a script file. A crash asks, since an empty answer
#   would let the command through. Same for a slow network.
################################################################################

import json
import os
import re
import shlex
import signal
import sys

from guard_cards import GH, GIT_LOCAL, card, git, leave_words, plain_card, read_file

# Options followed by a value, and those that are a plain switch in one command only
VALUED = set("""-R --repo -b --body -F --body-file -t --title -B --base -H --head -a --assignee -r --reviewer
    -l --label -m --milestone -p --project -n --notes --notes-file --target --ref -f --field --raw-field -X --method
    --input -q --jq --template -c --comment --match-head-commit --subject -A --author-email --add-reviewer
    --remove-reviewer --add-label --remove-label --add-assignee --remove-assignee --hostname --cache""".split())
SWITCHES = {"pr merge": "-m -r", "pr review": "-a -c -r", "pr create": "-f", "release create": "-p",
            "repo create": "-c -p"}
GIT_VALUED = {"commit": "-m --message -F --file -C -c --author --date --fixup --squash -t", "push": "-o --push-option",
              "rebase": "--onto -x --exec -s -X", "branch": "", "clean": "-e"}
SECONDS = 4  # to draw the card. The hook has 5, and past them the command would go through
TEMPORARY = ("/private/tmp/", "/tmp/", "/private/var/folders/", "/var/folders/")


# ── Reading the command ─────────────────────────────────────────────────────

def single(command):
    """The words of one literal command. None with a chain, pipe, redirect or variable."""
    command = command.strip().replace("\\\n", " ")
    bare = re.sub(r"'[^']*'|\"(?:\\.|[^\"\\$`])*\"|\\.", "_", command, flags=re.S)
    if re.search(r"[$`;&|<>()\n'\"]", bare):
        return None
    words = shlex.split(command)
    while words and re.match(r"\w+=", words[0]):
        words.pop(0)
    return words


def options(args, valued):
    """({option: [values]}, [other words])"""
    opts, words, rest = {}, [], iter(args)
    for arg in rest:
        if arg == "--":
            words += rest
        elif arg.startswith("--"):
            name, equals, value = arg.partition("=")
            opts.setdefault(name, []).append(value if equals or name not in valued else next(rest, ""))
        elif arg.startswith("-") and len(arg) > 1:
            for i, letter in enumerate(arg[1:], 2):
                name = "-" + letter
                if name in valued:
                    opts.setdefault(name, []).append(arg[i:] or next(rest, ""))
                    break
                opts.setdefault(name, []).append("")
        else:
            words.append(arg)
    return opts, words


def action(words, cwd):
    """The listed action these words run, as a dict, or None."""
    tool, args, folder = os.path.basename(words[0]) if words else "", words[1:], cwd
    if tool == "git":
        while args and args[0].startswith("-"):
            if args[0] == "-C" and len(args) > 1:
                folder = os.path.join(folder, os.path.expanduser(args[1]))
            args = args[2:] if args[0] in ("-C", "-c") else args[1:]
        name = args[0] if args else ""
        if name not in GIT_VALUED or {"--help", "--dry-run"} & set(args):
            return None
        opts, rest = options(args[1:], GIT_VALUED[name].split())
        if name == "rebase" and {"--continue", "--abort", "--skip", "--quit"} & set(opts) \
                or name == "clean" and "-n" in opts \
                or name == "branch" and not {"-D", "-f", "--force", "-M"} & set(opts) \
                or name in GIT_LOCAL and is_free(folder) \
                or name == "push" and stays_here(folder, rest):
            return None
        return {"name": name, "opts": opts, "words": rest, "folder": folder}
    if tool == "gh" and "--help" not in args and "-h" not in args:
        for switches in [set(), *(set(s.split()) for n, s in SWITCHES.items() if set(n.split()) <= set(args))]:
            opts, rest = options(args, VALUED - switches)
        name = " ".join(rest[:2])
        if rest[:1] == ["api"]:
            return api_write({"name": "api", "opts": opts, "words": rest[1:], "folder": cwd})
        if name in GH:
            return {"name": name, "opts": opts, "words": rest[2:], "folder": cwd}
    return None


def api_write(act):
    """A `gh api` call that can write, with its method and fields. None for a read."""
    opts, fields = act["opts"], {}
    for name in ("-f", "--raw-field", "-F", "--field"):
        for pair in opts.get(name, []):
            key, _, value = pair.partition("=")
            fields[key] = read_file(value[1:]) if value.startswith("@") and name in ("-F", "--field") else value
    if "--input" in opts:
        sent = json.loads(read_file(opts["--input"][0]) or "{}")
        fields.update(sent if isinstance(sent, dict) else {"datos": sent})
    method = (opts.get("-X") or opts.get("--method") or ["POST" if fields else "GET"])[-1].upper()
    if act["words"][:1] == ["graphql"]:
        if not re.search(r"\bmutation\b", str(fields.get("query"))):
            return None
    elif method == "GET":
        return None
    return {**act, "fields": fields, "method": method, "endpoint": (act["words"] or [""])[0]}


def is_free(folder):
    """Local actions do not ask in a temporary folder or in a repository marked for it."""
    return (os.path.realpath(folder) + "/").startswith(TEMPORARY) or git(folder, "config", "--get", "claude.askLocal") == "false"


def stays_here(folder, words):
    """A push to a folder of this computer publishes nothing."""
    remote = words[0] if words else "origin"
    return (git(folder, "remote", "get-url", "--push", remote) or remote).startswith(("/", "./", "../", "file://"))


# ── Listed actions inside a longer command ──────────────────────────────────

START = r"(?:^|[;&|\n(`{]|\b(?:do|then|else|sudo|time|command|xargs[^\n;|&]*)\s+|\s-c\s+[\"'])\s*(?:\w+=\S*\s+)*(?:[\w./~-]*/)?"
SKIP = r"(?:\s+-{1,2}[\w-]+(?:=\S+)?(?:\s+(?!(?:push|commit|rebase|branch|clean|pr|api)\b)(?:\"[^\"]*\"|[^\s-]\S*))?)*\s+"
MIXED_GH = re.compile(START + "gh" + SKIP + "(" + "|".join(GH) + r"|api)\b([^\n;|&]*)")
MIXED_GIT = re.compile(START + "git" + SKIP + r"(push|commit|rebase|branch|clean)\b(?!-)([^\n;|&]*)")
HEREDOC = re.compile(r"(?<!sh )<<-?\s*(['\"]?)(\w+)\1([^\n]*)\n.*?\n\s*\2(?=\n|$)", re.S)


def mixed(command, cwd):
    """The name of a listed action that a longer command seems to run, or None."""
    text = HEREDOC.sub(r" \3", command)
    for name, value in re.findall(r"(?:^|[\s;(])(\w+)=[\"']?(/[^\s;\"'$]*|\$\(mktemp)", text):
        text = re.sub(r"\$\{?" + name + r"\b\}?", "/tmp/x" if "mktemp" in value else value, text)
    for m in MIXED_GH.finditer(text):
        name, rest = m.groups()
        if re.search(r"\s(--help|-h)\b", rest):
            continue
        if name != "api":
            return name
        if "graphql" in rest:
            if "mutation" in command or re.search(r"=@|--input", rest):
                return "gh api"
        elif re.search(r"\s(-X|--method)[ =]?[\"']?(?!GET)[A-Z]{3}", rest) \
                or re.search(r"\s(-[fF]|--field|--raw-field|--input)\b", rest) and "GET" not in rest:
            return "gh api"
    for m in MIXED_GIT.finditer(text):
        name, rest = m.groups()
        folder = (re.findall(r"(?:\bcd|\s-C)\s+[\"']?([^\s\"';&|)]+)", text[:m.end()]) or [cwd])[-1]
        if re.search(r"--(help|dry-run|continue|abort|skip|quit)\b", rest) \
                or name == "branch" and not re.search(r"\s(-\w*[DfM]\w*|--force)\b", rest) \
                or name == "clean" and re.search(r"\s-\w*n", rest) \
                or name in GIT_LOCAL and is_free(os.path.join(cwd, os.path.expanduser(folder))):
            continue
        return "git " + name
    return None


# ── The answer ──────────────────────────────────────────────────────────────

def decide(command, cwd):
    """("ask", action), ("deny", name) or ("-", None). It runs nothing but `git config`."""
    if not re.search(r"\b(git|gh)\b", command):
        return "-", None
    words = single(command)
    if words is not None and os.path.basename((words or [""])[0]) in ("git", "gh"):
        act = action(words, cwd)
        return ("ask", act) if act else ("-", None)
    name = mixed(command, cwd)
    return ("deny", name) if name else ("-", None)


def answer(decision, reason, **more):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": decision,
                                             "permissionDecisionReason": reason, **more}}))


def main():
    event = json.load(sys.stdin)
    sent = event.get("tool_input", {})
    decision, found = decide(sent.get("command", ""), event.get("cwd") or os.getcwd())
    if decision == "deny":
        answer("deny", f"`{found}` asks the user, who has to read exactly what it does. Send it as a Bash call of its own: "
                       "one command, with literal values (no variables, pipes, redirects, `cd` or loops). Use `git -C <path>` "
                       "or `gh -R <owner/repo>` for the place, and a file with `--body-file` or `-F` for a long text. "
                       "Do every other step in separate calls, before or after.")
    elif decision == "ask":
        found["said"] = sent.get("description") or ""
        try:
            signal.signal(signal.SIGALRM, lambda *_: (_ for _ in ()).throw(TimeoutError()))
            signal.alarm(SECONDS)
            reach, shown, words = card(found)
        except Exception as e:
            signal.alarm(0)
            reach, shown, words = plain_card(found, type(e).__name__)
        signal.alarm(0)
        leave_words(event, words)
        answer("ask", reach, updatedInput={**sent, "description": shown})


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # a crash would otherwise let the command through unread
        answer("ask", f"bash-guard no ha podido leer el comando ({type(e).__name__})")
