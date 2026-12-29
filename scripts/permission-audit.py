#!/usr/bin/env python3
################################################################################
# How often Claude Code asks, about what, and how fast the answers come
#
# Description:
#   Reads the session records in ~/.claude/projects and reports the questions
#   about Bash commands: how many a day, which actions, how long the answers took,
#   and what bash-guard.py sent back to Claude. A time under 5 seconds hints at a
#   yes given without reading. Records last about 30 days, so run it before that.
#
#   It only reads. With --replay it also passes every recorded command through
#   today's bash-guard.py, as text, to see what a change to it would do.
#
# Usage:
#   ./scripts/permission-audit.py [--since 2026-12-30] [--replay]
################################################################################

import argparse
import collections
import datetime
import functools
import glob
import importlib.util
import json
import os
import sys

HOOKS = os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "claude", "hooks")
sys.path.insert(0, HOOKS)
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("bash_guard", os.path.join(HOOKS, "bash-guard.py"))
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)
# One git process for each folder, not for each command
guard.git = functools.lru_cache(maxsize=None)(guard.git)


def seconds(stamp):
    return datetime.datetime.fromisoformat(stamp.replace("Z", "+00:00")).timestamp()


def records(since):
    """Every Bash call with its decision: {id: {command, cwd, asked, started, decision}}"""
    calls, started = {}, {}
    for path in glob.glob(os.path.expanduser("~/.claude/projects/**/*.jsonl"), recursive=True):
        with open(path, encoding="utf-8", errors="replace") as file:
            for line in file:
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                stamp = row.get("timestamp") or ""
                if not stamp or stamp < since:
                    continue
                if row.get("type") == "call-started":
                    started.setdefault(row.get("toolUseId"), stamp)
                message = row.get("message")
                content = message.get("content") if isinstance(message, dict) else None
                for part in content if isinstance(content, list) else []:
                    if part.get("type") == "tool_use" and part.get("name") == "Bash":
                        calls.setdefault(part["id"], {"command": part["input"].get("command", ""), "asked": stamp,
                                                      "cwd": row.get("cwd") or "/", "session": row.get("sessionId")})
                    elif part.get("type") == "tool_result" and row.get("permissionDecision"):
                        calls.get(part.get("tool_use_id"), {}).setdefault("decision", row["permissionDecision"])
    for key, stamp in started.items():
        calls.get(key, {})["started"] = stamp
    return [c for c in calls.values() if "decision" in c]


def name_of(call):
    try:
        found = guard.decide(call["command"], call["cwd"])[1]
    except (OSError, ValueError):
        return "?"
    name = found["name"] if isinstance(found, dict) else found
    return (name or "otra cosa").replace("git ", "").replace("gh api", "api")


def show(title, counter):
    print(f"\n{title}")
    for name, times in counter.most_common(15):
        print(f"  {times:5}  {name}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--since", default="", help="first day to count, as 2026-12-30")
    parser.add_argument("--replay", action="store_true", help="pass every recorded command through the hook of today")
    options = parser.parse_args()
    calls = sorted(records(options.since), key=lambda c: c["asked"])
    asked = [c for c in calls if c["decision"].get("source", "").startswith("user")]
    days = len({c["asked"][:10] for c in calls}) or 1
    waits, last = [], {}
    for call in sorted((c for c in asked if "started" in c), key=lambda c: c["started"]):
        # Questions queue up, so one is on screen only when the one before is answered
        begin = max(seconds(call["asked"]), last.get(call["session"], 0))
        last[call["session"]] = seconds(call["started"])
        waits.append(seconds(call["started"]) - begin)
    waits.sort()
    print(f"{len(calls)} comandos en {days} días. {len(asked)} preguntas, {len(asked) / days:.0f} al día")
    print(f"Rechazadas por ti: {sum(c['decision']['decision'] == 'reject' for c in asked)}")
    print(f"Devueltas a Claude por el hook: {sum(c['decision'].get('source') == 'hook' and c['decision']['decision'] == 'reject' for c in calls)}")
    if waits:
        print(f"Tiempo en responder ({len(waits)} medidas): mediana {waits[len(waits) // 2]:.0f} s, "
              f"menos de 5 s el {100 * sum(w < 5 for w in waits) // len(waits)} %")
    show("Lo que pregunta:", collections.Counter(map(name_of, asked)))
    show("Quién lo pregunta:", collections.Counter(c["decision"].get("reasonCode", "?").split("+")[-1] for c in asked))
    if options.replay:
        verdicts = collections.Counter()
        for call in calls:
            try:
                verdicts[guard.decide(call["command"], call["cwd"])[0]] += 1
            except (OSError, ValueError):
                verdicts["ask"] += 1
        print(f"\nCon el hook de hoy: {verdicts['ask']} preguntarían, {verdicts['deny']} volverían a Claude, {verdicts['-']} pasarían")


if __name__ == "__main__":
    main()
