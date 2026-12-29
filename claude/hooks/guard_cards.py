#!/usr/bin/env python3
################################################################################
# The cards that bash-guard.py shows on top of a command that asks
#
# Description:
#   Turns an action found by bash-guard.py into a colour, a title and the lines
#   to read before saying yes. The colour says how far it reaches:
#
#     🟥 main, production or hard to undo    🟧 the team sees it    🟦 this computer
#
#   It only reads, from git and GitHub. Nothing here decides whether to ask, so a
#   mistake in this file gives a poorer card and never a missing question.
################################################################################

import difflib
import json
import os
import re
import subprocess

RED, ORANGE, BLUE = "🟥", "🟧", "🟦"
REACH = {RED: "Llega a la rama principal o a producción, o es difícil de deshacer",
         ORANGE: "Lo ve tu equipo", BLUE: "Solo en tu ordenador"}
# Claude Code cuts a description at about 2000 characters, and in a terminal of 37
# rows a taller card pushes its own title off the screen
CARD_LIMIT, ROWS, WIDTH = 1800, 18, 95

GH = {"pr merge": (RED, "🔀 MERGE"), "stack merge": (RED, "🔀 MERGE DE UN STACK"),
      "workflow run": (RED, "🚀 LANZAR WORKFLOW"), "pr close": (RED, "🚫 CERRAR PR"),
      "release create": (RED, "🏷️ RELEASE"), "release edit": (RED, "🏷️ EDITAR RELEASE"),
      "release delete": (RED, "🗑️ BORRAR RELEASE"), "repo create": (RED, "📦 CREAR REPOSITORIO"),
      "repo edit": (RED, "📦 CAMBIAR REPOSITORIO"), "repo delete": (RED, "🗑️ BORRAR REPOSITORIO"),
      "pr create": (ORANGE, "🆕 ABRIR PR"), "pr edit": (ORANGE, "✏️ EDITAR PR"),
      "pr ready": (ORANGE, "👀 PR LISTA PARA REVISAR"), "pr reopen": (ORANGE, "♻️ REABRIR PR"),
      "pr comment": (ORANGE, "💬 COMENTAR EN LA PR"), "pr review": (ORANGE, "💬 REVIEW"),
      "issue create": (ORANGE, "🆕 ABRIR ISSUE"), "issue edit": (ORANGE, "✏️ EDITAR ISSUE"),
      "issue close": (ORANGE, "🚫 CERRAR ISSUE"), "issue comment": (ORANGE, "💬 COMENTAR EN LA ISSUE"),
      "stack submit": (ORANGE, "📤 SUBIR EL STACK"), "stack push": (ORANGE, "📤 SUBIR EL STACK"),
      "stack sync": (ORANGE, "📤 SINCRONIZAR EL STACK"),
      "run cancel": (ORANGE, "⚙️ CANCELAR LA CI"), "run rerun": (ORANGE, "⚙️ RELANZAR LA CI")}
LOCAL = {"commit": "📝 COMMIT", "rebase": "🔧 REBASE", "branch": "✂️ BORRAR O MOVER RAMA LOCAL",
         "clean": "🧹 BORRAR ARCHIVOS SIN GUARDAR EN GIT"}


def run(*command):
    done = subprocess.run(command, capture_output=True, text=True)
    return done.stdout.strip() if done.returncode == 0 else ""


def git(folder, *args):
    return run("git", "-C", folder, *args)


def read_file(path):
    with open(os.path.expanduser(path), encoding="utf-8") as file:
        return file.read()


def first(opts, *names):
    return next((opts[n][-1] for n in names if n in opts), "")


def text_of(act):
    """The text the command publishes, read from its file when it is in one."""
    opts = act["opts"]
    path = first(opts, "--body-file", "--notes-file", "--file", "-F")
    if path and act["name"] != "api":
        return read_file(os.path.join(act["folder"], os.path.expanduser(path)))
    return "\n\n".join(opts.get("-m", []) + opts.get("--message", [])) \
        or first(opts, "--body", "-b", "--notes", "-n", "--comment", "-c")


def count(number, one, many):
    return f"{number} {one if number == 1 else many}"


def listing(lines, most=10):
    return lines[:most] + ([f"… y {len(lines) - most} más"] if len(lines) > most else [])


def pull(number, repo, folder):
    """What GitHub says about a pull request."""
    fields = "number,title,body,baseRefName,headRefName,isDraft,additions,deletions,changedFiles,reviewDecision,statusCheckRollup"
    found = subprocess.run(["gh", "pr", "view", *([number] if number else []), *(["-R", repo] if repo else []),
                            "--json", fields], capture_output=True, text=True, cwd=folder)
    return json.loads(found.stdout) if found.returncode == 0 else {}


def checks(pr):
    states = [(c.get("conclusion") or c.get("state") or "PENDING").upper() for c in pr["statusCheckRollup"] or []]
    good = sum(s in ("SUCCESS", "NEUTRAL", "SKIPPED") for s in states)
    waiting = sum(s in ("PENDING", "EXPECTED") for s in states)
    bad = len(states) - good - waiting
    ci = " ".join(t for n, t in ((good, f"✅ {good} bien"), (bad, f"❌ {bad} mal"), (waiting, f"⏳ {waiting} sin acabar")) if n)
    review = {"APPROVED": "✅ aprobada", "CHANGES_REQUESTED": "❌ piden cambios",
              "REVIEW_REQUIRED": "⏳ falta aprobarla"}.get(pr["reviewDecision"], "sin revisiones")
    return f"CI: {ci or 'sin checks'}  ·  Review: {review}"


def pr_lines(pr, number, repo):
    where = f"{repo.split('/')[-1]} · " if repo else ""
    if not pr:
        return [f"{where}PR #{number or '?'}", "⚠️ No he podido leer la PR en GitHub"]
    return [f"{where}PR #{pr['number']}{' (borrador)' if pr['isDraft'] else ''}", f"«{pr['title']}»"]


def changes(old, new):
    lines = [("🔴 " if d[0] == "-" else "🟢 ") + d[2:] for d in difflib.ndiff(old.splitlines(), new.splitlines())
             if d[0] in "-+" and d[2:].strip()]
    return [f"Texto: {count(sum(l[0] == '🔴' for l in lines), 'línea quitada', 'líneas quitadas')}, "
            f"{count(sum(l[0] == '🟢' for l in lines), 'línea nueva', 'líneas nuevas')}", *lines] if lines else ["El texto queda igual"]


def gh_card(act):
    name, opts, words, folder = act["name"], act["opts"], act["words"], act["folder"]
    color, title = GH[name]
    repo, text = first(opts, "-R", "--repo"), text_of(act)
    target = words[0] if words else ""
    link = re.search(r"github\.com/([^/]+/[^/]+)/(?:pull|issues)/(\d+)", target)
    if link:
        repo, target = link.groups()
    number, lines = target.lstrip("#"), []
    if name in ("pr merge", "stack merge"):
        pr = pull(number, repo, folder)
        title += f" A {pr['baseRefName'].upper()}" if pr else ""
        lines = pr_lines(pr, number, repo)
        if pr:
            lines += [f"{count(pr['changedFiles'], 'archivo', 'archivos')}  +{pr['additions']} −{pr['deletions']}", checks(pr)]
        lines += ["⚠️ Entran también las PR que tiene debajo en el stack"] * (name == "stack merge")
        lines += ["⚠️ Se salta las reglas de la rama"] * ("--admin" in opts)
        lines += ["Entrará sola cuando la CI acabe bien"] * ("--auto" in opts)
    elif name == "pr create":
        base, head = first(opts, "--base", "-B"), first(opts, "--head", "-H") or git(folder, "branch", "--show-current")
        lines = [f"{repo.split('/')[-1] or os.path.basename(folder)}{' · borrador' if {'--draft', '-d'} & set(opts) else ' · ⚠️ sin borrador'}",
                 f"«{first(opts, '--title', '-t')}»", f"{head} → {base or 'rama principal'}", "", text]
    elif name.startswith("pr "):
        pr = pull(number, repo, folder)
        lines = pr_lines(pr, number, repo)
        if name == "pr ready" and "--undo" in opts:
            title = "👀 PR DE VUELTA A BORRADOR"
        if name == "pr review":
            verdict = {"--approve": "✅ APROBAR", "-a": "✅ APROBAR", "--request-changes": "❌ PEDIR CAMBIOS EN", "-r": "❌ PEDIR CAMBIOS EN"}
            title = next((f"{verdict[o]} LA PR" for o in opts if o in verdict), title)
        if name == "pr edit":
            new = first(opts, "--title", "-t")
            lines += [f"🟢 Título nuevo: «{new}»"] * bool(new)
            lines += [f"{o.lstrip('-')}: {', '.join(v)}" for o, v in opts.items() if re.match(r"--(add|remove)-|--base|-B", o)]
            text = "\n".join(changes(pr["body"], text)) if pr and text else text
        lines += [checks(pr)] * bool(pr and name == "pr ready") + ["", text]
    elif name == "workflow run":
        fields = opts.get("-f", []) + opts.get("--field", []) + opts.get("-F", []) + opts.get("--raw-field", [])
        if re.search(r"deploy|release", target, re.I):
            title = "🚀 DEPLOY A PRODUCCIÓN" if any(re.search(r"=prod", f) for f in fields) else "🚀 DEPLOY"
        lines = [repo.split("/")[-1] or os.path.basename(folder), f"Workflow: {target}",
                 f"Rama: {first(opts, '--ref', '-r') or 'la principal'}", *fields]
    else:
        lines = [repo.split("/")[-1] or os.path.basename(folder), " ".join(words), first(opts, "--title", "-t"),
                 *(o for o in opts if o in ("--public", "--private", "--visibility", "--failed")), "", text]
    return color, title, lines


def api_card(act):
    """`gh api` writes: the same cards when they do the same as a gh command."""
    fields, endpoint, method = act["fields"], act["endpoint"], act["method"]
    repo = "/".join(re.findall(r"repos/([^/]+)/([^/]+)", endpoint)[0]) if "repos/" in endpoint else ""
    found = re.search(r"/(?:pulls|issues)/(\d+)", endpoint)
    number, body = found.group(1) if found else "", str(fields.get("body") or fields.get("b") or "")
    query = str(fields.get("query", ""))
    if number and re.search(r"/merge(-async)?$", endpoint):
        return gh_card({**act, "name": "pr merge", "opts": {"-R": [repo]}, "words": [number]})
    if re.search(r"/deployments|/dispatches", endpoint):
        return RED, "🚀 DEPLOY", [f"{method} {endpoint}", *(f"{k}: {v}" for k, v in fields.items())]
    if re.search(r"/merges$|merge-queue", endpoint) or re.search(r"\b(merge|enqueue)PullRequest|AutoMerge|mergeBranch", query):
        return RED, "🔀 MERGE", [endpoint, *(f"{k}: {v}" for k, v in fields.items())]
    if method == "DELETE" or re.search(r"\bdelete\w+\s*\(", query):
        return RED, "🗑️ BORRAR EN GITHUB", [endpoint, *(f"{k}: {v}" for k, v in fields.items())]
    thread = next((v for v in fields.values() if re.match(r"PRRT_", str(v))), "") or "".join(re.findall(r"PRRT_\w+", query)[:1])
    if thread or re.search(r"/(comments|replies|reviews)\b", endpoint):
        lines = [f"{repo.split('/')[-1]} · PR #{number}" if number else repo.split("/")[-1]]
        parent = re.search(r"/pulls/\d+/comments/(\d+)/replies", endpoint)
        if thread:
            asked = run("gh", "api", "graphql", "-f", "id=" + thread, "-f", "query=query($id:ID!){node(id:$id){...on "
                        "PullRequestReviewThread{pullRequest{number title}comments(first:1){nodes{author{login}body}}}}}",
                        "--jq", '.data.node|"PR #\\(.pullRequest.number) «\\(.pullRequest.title)»\\n'
                        'En el hilo de \\(.comments.nodes[0].author.login): \\(.comments.nodes[0].body[0:200])"')
            lines = asked.split("\n") if asked else ["Hilo " + thread]
        elif parent:
            asked = run("gh", "api", f"repos/{repo}/pulls/comments/{parent.group(1)}", "--jq", '"\\(.user.login): \\(.body[0:200])"')
            lines += ["En respuesta a " + asked] * bool(asked)
        closes = "resolveReviewThread" in query
        title = "💬 RESPONDER" if body else "✔️" if closes else "💬 REVIEW" if "reviews" in endpoint else "💬 COMENTARIO"
        title += " Y CERRAR EL HILO" if body and closes else " CERRAR EL HILO" if closes else " EN LA PR" if body else ""
        return ORANGE, "✏️ CAMBIAR UN COMENTARIO" if method == "PATCH" else title, [*lines, "", body]
    guarded = re.search(r"/git/refs|/contents/|/rulesets|/protection|/collaborators", endpoint)
    shown = [query] if query else [f"{method} {endpoint}"]
    return RED if guarded else ORANGE, "✍️ ESCRIBIR EN GITHUB", [*shown, *(f"{k}: {v}" for k, v in fields.items() if k != "query")]


def push_card(act):
    opts, folder = act["opts"], act["folder"]
    current = git(folder, "branch", "--show-current")
    remote, refs = (act["words"] or ["origin"])[0], act["words"][1:] or [current]
    pairs = [(r.lstrip("+").partition(":")[0].replace("HEAD", current), (r.partition(":")[2] or r.lstrip("+")).replace("HEAD", current))
             for r in refs]
    targets = [t.removeprefix("refs/heads/") for _, t in pairs]
    force = any(re.match(r"-f$|--force", o) for o in opts) or any(r.startswith("+") for r in refs)
    to_main = bool({"main", "master"} & set(targets)) or bool({"--all", "--mirror", "--branches"} & set(opts))
    lines = [f"{os.path.basename(git(folder, 'rev-parse', '--show-toplevel'))} · {', '.join(targets)}"]
    if {"--delete", "-d"} & set(opts) or any(r.startswith(":") for r in refs):
        return RED, "🗑️ BORRAR RAMA REMOTA", lines
    if {"--tags", "--follow-tags"} & set(opts) or any("tags/" in t or git(folder, "tag", "--list", t) for t in targets):
        return RED, "🏷️ PUBLICAR ETIQUETA", lines
    for source, target in pairs[:3]:
        known = f"{remote}/{target}" if git(folder, "rev-parse", "--verify", "-q", f"{remote}/{target}") else f"{remote}/HEAD"
        commits = git(folder, "log", "--format=%h %s", f"{known}..{source}").splitlines()
        lines += [f"{count(len(commits), 'commit nuevo', 'commits nuevos')}{' en ' + target if len(pairs) > 1 else ''}:", *listing(commits, 8)]
    lines += ["⚠️ Reescribe lo que ya hay en la rama"] * force
    title = "PUSH FORZADO" if force else "PUSH"
    if to_main:
        return RED, f"{'⚠️' if force else '⬆️'} {title} A {(targets[0] if len(targets) == 1 else 'la rama principal').upper()}", lines
    return ORANGE, f"{'⚠️' if force else '📤'} {title} A TU RAMA", lines


def local_card(act):
    name, opts, words, folder = act["name"], act["opts"], act["words"], act["folder"]
    lines = [f"{os.path.basename(git(folder, 'rev-parse', '--show-toplevel'))} · rama {git(folder, 'branch', '--show-current') or '(ninguna)'}"]
    if name == "commit":
        everything = {"-a", "--all"} & set(opts)
        files = git(folder, "diff", "--name-only", "HEAD" if everything else "--cached", *(["--", *words] if words else [])).splitlines()
        lines += ["⚠️ Cambia el último commit"] * ("--amend" in opts) + [text_of(act), ""]
        lines += [f"{count(len(files), 'archivo', 'archivos')}:", *listing(files, 12)]
    elif name == "rebase":
        lines += ["Sobre " + (first(opts, "--onto") or (words or ["su rama remota"])[0])]
    elif name == "clean":
        lines += listing(git(folder, "clean", "-nd", *(["-x"] if "-x" in opts else []), *words).splitlines(), 15)
    else:
        lines += [f"{w}: {git(folder, 'log', '-1', '--format=%h %s', w)}" for w in words]
    return BLUE, LOCAL[name], lines


def card(act):
    build = {"api": api_card, "push": push_card}.get(act["name"]) or (local_card if act["name"] in LOCAL else gh_card)
    color, title, lines = build(act)
    shown = re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()
    fits, rows, size, every = [], 0, 0, shown.split("\n")
    for line in every:
        rows, size = rows + len(line) // WIDTH + 1, size + len(line) + 1
        if rows > ROWS or size > CARD_LIMIT:
            fits += [line[:WIDTH] + "…"] * (not fits)
            fits += ["", f"✂️ Faltan {len(every) - len(fits)} líneas. Si no las has visto enteras en el chat, di que no"]
            break
        fits.append(line)
    shown = "\n".join(fits)
    return color, f"{color * 3}  {title}  {color * 3}\n\n{shown}"
