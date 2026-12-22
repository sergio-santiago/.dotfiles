#!/usr/bin/env python3
################################################################################
# Claude Code: ask before `gh api` writes to GitHub (PreToolUse hook)
#
# Description:
#   A permission rule matches a prefix, so it cannot tell `gh api` reading from
#   `gh api -X DELETE`. This hook reads the whole command instead.
#
#     ask    a `gh api` call that can write: a method other than GET, a body flag
#            (-f, -F, --field, --raw-field, --input) without an explicit GET,
#            since a body turns gh's default method into POST, or a GraphQL
#            `mutation`. The question says what it writes and where.
#     allow  every part is a `gh api` read, a filter from SAFE_FILTERS (but not
#            `sort -o`) or a `cd`, with no substitution and no redirect other
#            than to /dev/null or between stdout and stderr.
#     -      anything else. The normal rules and mode decide.
#
#   A command it cannot parse asks, and so does a crash, since an empty answer
#   would let the command through.
#
#   It used to decide `rm` and `git reset` too. Telling a harmless rm from the
#   command text took most of the code, and its questions were nearly all about
#   scratch files, so they were approved unread. Those go to auto mode now.
################################################################################

import json
import os
import re
import shlex
import sys

SEPARATORS = {"|", "||", "&&", ";", "&", "(", ")", "\n"}
REDIRECTS = {">", ">>", ">&", "<", "&>"}
# Words a command can sit behind without being an argument of them
KEYWORDS = {"do", "then", "else", "elif", "if", "while", "until", "{", "!"}
NAME = r"[A-Za-z_]\w*"
ASSIGNMENT = re.compile(NAME + r"=.*", re.S)
HEREDOC = re.compile(r"<<-?\s*(['\"]?)(" + NAME + r")\1")
SUBSTITUTION = re.compile(r"\$\(|`|<\(")

SAFE_FILTERS = {"jq", "head", "tail", "grep", "rg", "wc", "sort", "uniq", "cut",
                "tr", "base64", "column", "cat", "echo", "printf", "true"}
BODY_FLAGS = ("-f", "-F", "--field", "--raw-field", "--input")


def answer(decision, reason):
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": decision,
        "permissionDecisionReason": reason,
    }}))
    sys.exit(0)


# ── Reading the command ─────────────────────────────────────────────────────

def tokens(lexer):
    """shlex glues adjacent punctuation, so `);` arrives as one token that is
    neither a separator nor a redirect, and the command after it went unread.
    Unknown runs of punctuation are split into single characters."""
    for token in lexer:
        if token and set(token) <= set("();<>|&") \
                and token not in SEPARATORS and token not in REDIRECTS:
            yield from token
        else:
            yield token


def segments(command):
    """The words of each simple command, split at every separator."""
    lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
    lexer.whitespace = " \t\r"  # keep newlines: they separate commands
    lexer.commenters = ""
    lexer.wordchars += "$`=,.:/@%+~*?[]{}^!-"
    out, current = [], []
    for token in tokens(lexer):
        if token not in SEPARATORS:
            current.append(token)
        elif current:
            out.append(current)
            current = []
    return out + [current] if current else out


def strip_heredocs(command):
    """The command without heredoc bodies, which are data and not commands."""
    out, delimiter, strip_tabs = [], None, False
    for line in command.split("\n"):
        if delimiter is not None:
            if (line.lstrip("\t") if strip_tabs else line) == delimiter:
                delimiter = None
            continue
        m = HEREDOC.search(line)
        if m:
            delimiter, strip_tabs = m.group(2), line[m.start():].startswith("<<-")
            line = line[:m.start()] + line[m.end():]
        out.append(line)
    return "\n".join(out)


def words(seg):
    """The command words: no redirects or their targets, no leading VAR=x or
    keyword, so `do rm x` reads as `rm x`."""
    out, skip = [], False
    for t in seg:
        if skip:
            skip = False
        elif t in REDIRECTS:
            skip = True
            if out and out[-1] in ("1", "2"):
                out.pop()
        else:
            out.append(t)
    while out and (out[0] in KEYWORDS or ASSIGNMENT.fullmatch(out[0])):
        out.pop(0)
    return out


def redirects_somewhere(seg):
    """A redirect other than to /dev/null or between stdout and stderr."""
    for i, t in enumerate(seg):
        target = seg[i + 1] if i + 1 < len(seg) else ""
        if (t in (">", ">>", "&>") and target != "/dev/null") or t == "<" \
                or (t == ">&" and target not in ("1", "2")):
            return True
    return False


# ── gh api ──────────────────────────────────────────────────────────────────

def gh_api_write(args):
    """What a `gh api` call with these arguments writes, or None for a read."""
    if args and args[0] == "graphql":
        text = " ".join(args)
        if not re.search(r"\bmutation\b", text, re.I):
            return None
        names = re.findall(r"\b(\w+)\s*\(\s*input\s*:", text)
        return "GraphQL mutation " + ", ".join(dict.fromkeys(names)) if names else "GraphQL mutation"
    method, body, endpoint, skip = None, False, "", False
    for i, arg in enumerate(args):
        if skip:
            skip = False
        elif arg in ("-X", "--method") and i + 1 < len(args):
            method, skip = args[i + 1], True
        elif arg.startswith("--method="):
            method = arg.split("=", 1)[1]
        elif arg.startswith("-X") and len(arg) > 2:
            method = arg[2:]
        elif arg in BODY_FLAGS:
            body = skip = True
        elif re.match(r"-[fF].|--(field|raw-field|input)=", arg):
            body = True
        elif not arg.startswith("-") and not endpoint:
            endpoint = arg
    method = (method or ("POST" if body else "GET")).upper()
    return None if method == "GET" else f"{method} {endpoint}".strip()


def main():
    command = json.load(sys.stdin).get("tool_input", {}).get("command", "")
    if not re.search(r"\bgh\s+api\b", command):
        return
    try:
        parts = segments(strip_heredocs(command))
    except ValueError:
        answer("ask", "gh api in a command that could not be parsed")

    writes = [w for seg in parts for i in range(len(seg) - 1)
              if seg[i:i + 2] == ["gh", "api"] and (w := gh_api_write(seg[i + 2:]))]
    if writes:
        answer("ask", "Writes to GitHub: " + " · ".join(dict.fromkeys(writes)))

    if SUBSTITUTION.search(command) or any(redirects_somewhere(seg) for seg in parts):
        return
    for seg in parts:
        w = words(seg)
        if not w or w[0] == "cd" or w[:2] == ["gh", "api"]:
            continue
        if w[0] not in SAFE_FILTERS or (w[0] == "sort" and "-o" in w):
            return
    answer("allow", "only reads through gh api")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # a crash would otherwise let the command through unread
        answer("ask", f"bash-guard could not read the command ({type(e).__name__})")
