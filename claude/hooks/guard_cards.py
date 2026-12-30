#!/usr/bin/env python3
################################################################################
# The cards that bash-guard.py shows on top of a command that asks
#
# Description:
#   Turns an action found by bash-guard.py into a box with its name and how far it
#   reaches, and the rows to read before saying yes:
#
#     🔹 LOCAL     it does not leave this computer
#     🔶 REMOTO    it reaches GitHub: a branch, a PR, a comment
#     🛑 CRÍTICO   main, production or hard to undo. Its box has a double line
#
#   Claude Code shows the text with no colour and no bold, so the look comes from
#   the box, the columns and the emoji. An emoji in the box has to be two columns
#   wide in every terminal, which leaves out the ones that end in U+FE0F, like the
#   pencil or the bin: they would bend the right side.
#
#   It only reads, from git and GitHub. Nothing here decides whether to ask, so a
#   mistake in this file gives a poorer card and never a missing question.
################################################################################

import collections
import difflib
import json
import os
import re
import subprocess
import textwrap
import unicodedata

LOCAL, REMOTE, CRITICAL = "🔹 LOCAL", "🔶 REMOTO", "🛑 CRÍTICO"
REACH = {LOCAL: "No sale de tu ordenador", REMOTE: "Llega a GitHub",
         CRITICAL: "Rama principal, producción o difícil de deshacer"}

GH = {"pr merge": (CRITICAL, "🔀", "MERGE"), "stack merge": (CRITICAL, "🔀", "MERGE DE UN STACK"),
      "workflow run": (CRITICAL, "🤖", "LANZAR UN WORKFLOW"), "pr close": (CRITICAL, "🚫", "CERRAR UNA PR"),
      "release create": (CRITICAL, "📦", "PUBLICAR UNA RELEASE"), "release edit": (CRITICAL, "📦", "EDITAR UNA RELEASE"),
      "release delete": (CRITICAL, "🔥", "BORRAR UNA RELEASE"), "repo create": (CRITICAL, "🆕", "CREAR UN REPOSITORIO"),
      "repo edit": (CRITICAL, "🔧", "CAMBIAR UN REPOSITORIO"), "repo delete": (CRITICAL, "🔥", "BORRAR UN REPOSITORIO"),
      "pr create": (REMOTE, "🆕", "ABRIR UNA PR"), "pr edit": (REMOTE, "📄", "EDITAR UNA PR"),
      "pr ready": (REMOTE, "👀", "PR LISTA PARA REVISAR"), "pr reopen": (REMOTE, "🔓", "REABRIR UNA PR"),
      "pr comment": (REMOTE, "💬", "COMENTAR EN UNA PR"), "pr review": (REMOTE, "🔍", "REVIEW DE UNA PR"),
      "issue create": (REMOTE, "🎫", "ABRIR UNA ISSUE"), "issue edit": (REMOTE, "🎫", "EDITAR UNA ISSUE"),
      "issue close": (REMOTE, "🎫", "CERRAR UNA ISSUE"), "issue comment": (REMOTE, "💬", "COMENTAR EN UNA ISSUE"),
      "stack submit": (REMOTE, "📚", "SUBIR EL STACK"), "stack push": (REMOTE, "📚", "SUBIR EL STACK"),
      "stack sync": (REMOTE, "📚", "SINCRONIZAR EL STACK"),
      "run cancel": (REMOTE, "🚧", "CANCELAR LA CI"), "run rerun": (REMOTE, "🔁", "RELANZAR LA CI")}
GIT_LOCAL = {"commit": ("📝", "COMMIT"), "rebase": ("🔧", "REBASE"), "branch": ("🪓", "BORRAR O MOVER UNA RAMA LOCAL"),
             "clean": ("🧹", "BORRAR ARCHIVOS SIN GUARDAR EN GIT")}

# Claude Code cuts the text at about 2000 characters, and in a terminal of 37 rows
# a taller card pushes its own title off the screen
CHARACTERS, ROWS, WIDTH, COLUMN = 1850, 17, 76, 13


# ── Drawing ─────────────────────────────────────────────────────────────────

def columns(text):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 0 if unicodedata.combining(c) else 1 for c in text)


def box(level, icon, title):
    """A title that does not fit, like one with a long branch, goes on in the next line of the box."""
    corners = "╔═╗║╚╝" if level == CRITICAL else "╭─╮│╰╯"
    left, right = f" {icon}  ", f"{level} "
    lines = []
    for part in textwrap.wrap(title, WIDTH - columns(left) - columns(right) - 1) or [""]:
        gap = " " * (WIDTH - columns(left) - columns(part) - columns(right))
        lines.append(corners[3] + left + part + gap + right + corners[3])
        left, right = " " * columns(left), " " * columns(right)
    return [corners[0] + corners[1] * WIDTH + corners[2], *lines, corners[4] + corners[1] * WIDTH + corners[5]]


def draw(level, icon, title, rows):
    """The box and its rows. A row is (label, text), and a None is an empty line."""
    lines = []
    for row in rows:
        if row is None:
            lines += [""] if lines and lines[-1] else []
            continue
        label, text = row
        for line in str(text).rstrip().split("\n"):
            indent = line[:len(line) - len(line.lstrip())]
            for part in textwrap.wrap(line, WIDTH - COLUMN + 1, subsequent_indent=indent, drop_whitespace=True) or [""]:
                lines.append(f"  {label:<{COLUMN - 2}}{part}".rstrip())
                label = ""
    head, fits = box(level, icon, title), []
    size = sum(len(line) + 1 for line in head)
    for line in lines:
        size += len(line) + 1
        if len(fits) == ROWS + 3 - len(head) or size > CHARACTERS:
            left = len(lines) - len(fits)
            fits += ["", f"  🔎 Faltan {left} líneas. Si no las has visto enteras en el chat, di que no"]
            break
        fits.append(line)
    return "\n".join(head + fits)


def count(number, one, many):
    return f"{number} {one if number == 1 else many}"


def listing(lines, most):
    return "\n".join(lines[:most] + ([f"… y {len(lines) - most} más"] if len(lines) > most else []))


def short(path, most=38):
    """`app/…/Reports/File.php`: the start and as much of the end as fits."""
    parts = path.split("/")
    while len("/".join(parts)) > most and len(parts) > 3:
        parts = [parts[0], "…", *parts[3 if parts[1] == "…" else 2:]]
    return "/".join(parts)


# ── Reading ─────────────────────────────────────────────────────────────────

def run(*command, cwd=None):
    done = subprocess.run(command, capture_output=True, text=True, cwd=cwd)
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


def place(folder, branch=None):
    """`branch · repository`"""
    root = os.path.basename(git(folder, "rev-parse", "--show-toplevel")) or os.path.basename(folder)
    return f"{branch or git(folder, 'branch', '--show-current') or '(ninguna)'} · {root}"


def short_repo(repo, folder):
    return repo.split("/")[-1] or os.path.basename(git(folder, "rev-parse", "--show-toplevel") or folder)


def pull(number, repo, folder):
    """What GitHub says about a pull request."""
    fields = "number,title,body,baseRefName,headRefName,isDraft,additions,deletions,changedFiles,reviewDecision,statusCheckRollup"
    return json.loads(run("gh", "pr", "view", *([number] if number else []), *(["-R", repo] if repo else []),
                          "--json", fields, cwd=folder) or "{}")


def pr_rows(pr, number, repo, folder):
    where = short_repo(repo, folder)
    if not pr:
        return [("PR", f"#{number or '?'} · {where}"), ("Ojo", "No he podido leer la PR en GitHub")]
    return [("PR", f"#{pr['number']} · {where}{' · en borrador' if pr['isDraft'] else ''}"), ("Título", pr["title"])]


def check_rows(pr):
    states = [(c.get("conclusion") or c.get("state") or "PENDING").upper() for c in pr["statusCheckRollup"] or []]
    good = sum(s in ("SUCCESS", "NEUTRAL", "SKIPPED") for s in states)
    waiting = sum(s in ("PENDING", "EXPECTED") for s in states)
    bad = len(states) - good - waiting
    parts = [f"✅ {good} bien"] * bool(good) + [f"❌ {bad} mal"] * bool(bad) + [f"⏳ {waiting} sin acabar"] * bool(waiting)
    review = {"APPROVED": "✅ aprobada", "CHANGES_REQUESTED": "❌ piden cambios"}.get(pr["reviewDecision"], "sin aprobar")
    return [("CI", "   ".join(parts) or "sin checks"), ("Review", review)]


def change_rows(old, new):
    """Each block of a text that changes, before and after."""
    old, new, rows = old.splitlines(), new.splitlines(), []
    for kind, a, b, c, d in difflib.SequenceMatcher(None, old, new, autojunk=False).get_opcodes():
        before, after = "\n".join(old[a:b]).strip("\n"), "\n".join(new[c:d]).strip("\n")
        if kind != "equal" and (before.strip() or after.strip()):
            rows += [None] + [("Antes", before)] * bool(before.strip()) + [("Ahora", after)] * bool(after.strip())
    return rows or [("Texto", "queda igual")]


# ── gh ──────────────────────────────────────────────────────────────────────

def gh_card(act):
    name, opts, words, folder = act["name"], act["opts"], act["words"], act["folder"]
    level, icon, title = GH[name]
    repo, text = first(opts, "-R", "--repo"), text_of(act)
    target = words[0] if words else ""
    link = re.search(r"github\.com/([^/]+/[^/]+)/(?:pull|issues)/(\d+)", target)
    if link:
        repo, target = link.groups()
    number = target.lstrip("#")
    if name == "workflow run":
        fields = opts.get("-f", []) + opts.get("--field", []) + opts.get("-F", []) + opts.get("--raw-field", [])
        if re.search(r"deploy|release", target, re.I):
            icon, title = "🚀", "DEPLOY A PRODUCCIÓN" if any(re.search(r"=prod", f) for f in fields) else "DEPLOY"
        rows = [("Rama", f"{first(opts, '--ref', '-r') or 'la principal'} · {short_repo(repo, folder)}"), ("Workflow", target)]
        return level, icon, title, rows + [("Opciones", " · ".join(fields))] * bool(fields)
    if name == "pr create":
        head = first(opts, "--head", "-H") or git(folder, "branch", "--show-current")
        draft = "en borrador" if {"--draft", "-d"} & set(opts) else "lista para revisar"
        return level, icon, title, [("Título", first(opts, "--title", "-t") or "(el del commit)"),
                                    ("Rama", f"{head} → {first(opts, '--base', '-B') or 'la principal'}"),
                                    ("Estado", f"{draft} · {short_repo(repo, folder)}"), None, ("Texto", text or "(vacío)")]
    if not name.startswith("pr ") and name != "stack merge":
        rows = [("Dónde", short_repo(repo, folder))] + [("Cuál", " ".join(words))] * bool(words)
        rows += [("Título", first(opts, "--title", "-t"))] * bool(first(opts, "--title", "-t"))
        rows += [("Opciones", " ".join(o for o in opts if o in ("--public", "--private", "--visibility", "--failed")))]
        return level, icon, title, [r for r in rows if r[1]] + [None, ("Texto", text)] * bool(text)

    pr = pull(number, repo, folder)
    rows = pr_rows(pr, number, repo, folder)
    if name in ("pr merge", "stack merge"):
        if pr:
            title += f" A {pr['baseRefName'].upper()}"
            rows += [("Cambios", f"{count(pr['changedFiles'], 'archivo', 'archivos')}   +{pr['additions']} −{pr['deletions']}"),
                     *check_rows(pr)]
        rows += [("Ojo", "Entran también las PR que tiene debajo en el stack")] * (name == "stack merge")
        rows += [("Ojo", "Se salta las reglas de la rama")] * ("--admin" in opts)
        rows += [("Ojo", "Entrará sola cuando la CI acabe bien")] * ("--auto" in opts)
        return level, icon, title, rows
    if name == "pr ready":
        if "--undo" in opts:
            title = "PR DE VUELTA A BORRADOR"
        return level, icon, title, rows + (check_rows(pr) if pr else [])
    if name == "pr review" and {"--approve", "-a"} & set(opts):
        icon, title = "✅", "APROBAR UNA PR"
    elif name == "pr review" and {"--request-changes", "-r"} & set(opts):
        icon, title = "❌", "PEDIR CAMBIOS EN UNA PR"
    if name == "pr edit":
        new = first(opts, "--title", "-t")
        rows += [("Nuevo", new)] * bool(new)
        names = {"--add-reviewer": "+ Revisor", "--remove-reviewer": "− Revisor", "--add-label": "+ Etiqueta",
                 "--remove-label": "− Etiqueta", "--add-assignee": "+ Asignada", "--remove-assignee": "− Asignada",
                 "--base": "Nueva base", "-B": "Nueva base"}
        rows += [(names[o], ", ".join(v)) for o, v in opts.items() if o in names]
        return level, icon, title, rows + (change_rows(pr["body"], text) if pr and text else [None, ("Texto", text)] * bool(text))
    return level, icon, title, rows + [None, ("Texto", text)] * bool(text)


def api_card(act):
    """`gh api` writes: the same cards when they do the same as a gh command."""
    fields, endpoint, method, folder = act["fields"], act["endpoint"], act["method"], act["folder"]
    repo = "/".join(re.findall(r"repos/([^/]+)/([^/]+)", endpoint)[0]) if "repos/" in endpoint else ""
    found = re.search(r"/(?:pulls|issues)/(\d+)", endpoint)
    number, body = found.group(1) if found else "", str(fields.get("body") or fields.get("b") or "")
    query = str(fields.get("query", ""))
    what = [("Petición", query or f"{method} {endpoint}"), *((k[:10], v) for k, v in fields.items() if k != "query")]
    if number and re.search(r"/merge(-async)?$", endpoint):
        return gh_card({**act, "name": "pr merge", "opts": {"-R": [repo]}, "words": [number]})
    if re.search(r"/deployments|/dispatches", endpoint):
        return CRITICAL, "🚀", "DEPLOY", what
    if re.search(r"/merges$|merge-queue", endpoint) or re.search(r"\b(merge|enqueue)PullRequest|AutoMerge|mergeBranch", query):
        return CRITICAL, "🔀", "MERGE", what
    if method == "DELETE" or re.search(r"\bdelete\w+\s*\(", query):
        return CRITICAL, "🔥", "BORRAR EN GITHUB", what
    thread = next((v for v in fields.values() if re.match(r"PRRT_", str(v))), "") or "".join(re.findall(r"PRRT_\w+", query)[:1])
    if not thread and not re.search(r"/(comments|replies|reviews)\b", endpoint):
        guarded = re.search(r"/git/refs|/contents/|/rulesets|/protection|/collaborators", endpoint)
        return CRITICAL if guarded else REMOTE, "🌐", "ESCRIBIR EN GITHUB", what

    rows = [("PR" if "/pulls/" in endpoint else "Dónde", f"#{number} · {short_repo(repo, folder)}" if number else short_repo(repo, folder))]
    parent = re.search(r"/pulls/\d+/comments/(\d+)/replies", endpoint)
    if thread:
        asked = run("gh", "api", "graphql", "-f", "id=" + thread, "-f", "query=query($id:ID!){node(id:$id){...on "
                    "PullRequestReviewThread{pullRequest{number title}comments(first:1){nodes{author{login}body}}}}}", "--jq",
                    ".data.node|[.pullRequest.number,.pullRequest.title,.comments.nodes[0].author.login,.comments.nodes[0].body[0:160]]")
        number, name, author, said = json.loads(asked) if asked else ("?", "", "", "")
        rows = [("PR", f"#{number}")] + [("Título", name)] * bool(name) + [("Para " + author[:6], f"«{' '.join(said.split())}»")] * bool(author)
    elif parent:
        asked = run("gh", "api", f"repos/{repo}/pulls/comments/{parent.group(1)}", "--jq", "[.user.login,.body[0:160]]")
        author, said = json.loads(asked) if asked else ("", "")
        rows += [("Para " + author[:6], f"«{' '.join(said.split())}»")] * bool(author)
    closes = "resolveReviewThread" in query
    if method == "PATCH":
        title = "CAMBIAR UN COMENTARIO"
    elif thread or parent:
        title = "RESPONDER Y CERRAR EL HILO" if body and closes else "CERRAR UN HILO" if closes else "RESPONDER EN UNA PR"
    else:
        title = "REVIEW DE UNA PR" if "reviews" in endpoint else "COMENTAR"
    return REMOTE, "✅" if closes and not body else "💬", title, rows + [None, ("Texto", body)] * bool(body)


# ── git ─────────────────────────────────────────────────────────────────────

def push_card(act):
    opts, folder = act["opts"], act["folder"]
    current = git(folder, "branch", "--show-current")
    remote, refs = (act["words"] or ["origin"])[0], act["words"][1:] or [current]
    pairs = [(r.lstrip("+").partition(":")[0].replace("HEAD", current), (r.partition(":")[2] or r.lstrip("+")).replace("HEAD", current))
             for r in refs]
    targets = [t[len("refs/heads/"):] if t.startswith("refs/heads/") else t for _, t in pairs]
    force = any(re.match(r"-f$|--force", o) for o in opts) or any(r.startswith("+") for r in refs)
    to_main = bool({"main", "master"} & set(targets)) or bool({"--all", "--mirror", "--branches"} & set(opts))
    rows = [("Rama" if len(targets) == 1 else "Ramas", place(folder, "\n".join(targets)))]
    if {"--delete", "-d"} & set(opts) or any(r.startswith(":") for r in refs):
        return CRITICAL, "🔥", "BORRAR UNA RAMA REMOTA", rows
    if {"--tags", "--follow-tags"} & set(opts) or any("tags/" in t or git(folder, "tag", "--list", t) for t in targets):
        return CRITICAL, "🔖", "PUBLICAR UNA ETIQUETA", rows
    for source, target in pairs[:3]:
        known = f"{remote}/{target}" if git(folder, "rev-parse", "--verify", "-q", f"{remote}/{target}") else f"{remote}/HEAD"
        commits = git(folder, "log", "--format=%h  %s", f"{known}..{source}").splitlines()
        commits = [c if len(c) <= WIDTH - COLUMN else c[:WIDTH - COLUMN - 1] + "…" for c in commits]
        rows += [None, ("Commits", count(len(commits), "nuevo", "nuevos") + (f" en {target}" if len(pairs) > 1 else ""))]
        rows += [("", listing(commits, 8 // min(len(pairs), 3)))] * bool(commits)
    rows += [None, ("Ojo", "Reescribe lo que ya hay en la rama")] * force
    title = "PUSH FORZADO" if force else "PUSH"
    if to_main:
        return CRITICAL, "💥" if force else "📤", f"{title} A {(targets[0] if len(targets) == 1 else 'la rama principal').upper()}", rows
    return REMOTE, "💥" if force else "📤", f"{title} A TU RAMA", rows


def file_rows(folder, *which):
    """The files of a commit with their size: one by one when they are few, or by folder."""
    new = {l.split("\t")[-1] for l in git(folder, "diff", "--no-renames", "--name-status", *which).splitlines() if l[0] == "A"}
    gone = {l.split("\t")[-1] for l in git(folder, "diff", "--no-renames", "--name-status", *which).splitlines() if l[0] == "D"}
    sizes = []
    for line in git(folder, "diff", "--no-renames", "--numstat", *which).splitlines():
        plus, minus, path = line.split("\t", 2)
        sizes.append((path, int(plus.replace("-", "0")), int(minus.replace("-", "0"))))
    if not sizes:
        return [("Archivos", "ninguno preparado")]
    if len(sizes) <= 6:
        shown = [(short(p), a, b, "nuevo" if p in new else "borrado" if p in gone else "") for p, a, b in sizes]
    else:
        groups = collections.defaultdict(list)
        for path, plus, minus in sizes:
            groups[os.path.dirname(path) or "(raíz)"].append((plus, minus))
        shown = [(short(g), sum(a for a, _ in v), sum(b for _, b in v), count(len(v), "archivo", "archivos")) for g, v in groups.items()]
        shown.sort(key=lambda g: -g[1] - g[2])
    wide = max(len(name) for name, *_ in shown[:6])
    lines = [f"{name:<{wide}}   {f'+{a} −{b}':<12} {note}".rstrip() for name, a, b, note in shown]
    return [("Archivos", f"{len(sizes)}   +{sum(s[1] for s in sizes)} −{sum(s[2] for s in sizes)}"), ("", listing(lines, 6))]


def local_card(act):
    name, opts, words, folder = act["name"], act["opts"], act["words"], act["folder"]
    icon, title = GIT_LOCAL[name]
    rows = [("Rama", place(folder))]
    if name == "commit":
        subject, _, detail = text_of(act).strip().partition("\n")
        detail = [line for line in detail.splitlines() if line.strip()]
        rows += [("Ojo", "Cambia el último commit")] * ("--amend" in opts) + [("Mensaje", subject or "(el de antes, o se abre el editor)")]
        rows += [("", f"(y {count(len(detail), 'línea', 'líneas')} de detalle)")] * bool(detail)
        rows += [None, *file_rows(folder, "HEAD" if {"-a", "--all"} & set(opts) or words else "--cached", *(["--", *words] if words else []))]
    elif name == "rebase":
        rows += [("Sobre", first(opts, "--onto") or (words or ["su rama remota"])[0])]
    elif name == "clean":
        rows += [("Se borra", listing([line.replace("Would remove ", "") for line in
                                       git(folder, "clean", "-nd", *(["-x"] if "-x" in opts else []), *words).splitlines()], 12))]
    else:
        rows = [("Ramas" if len(words) > 1 else "Rama", listing(words, 5)), ("Dónde", place(folder).split(" · ")[-1]), None]
        rows += [("Último", git(folder, "log", "-1", "--format=%h  %s", w) or "(no existe)") for w in words[:5]]
    return LOCAL, icon, title, rows


# ── The card ────────────────────────────────────────────────────────────────

def card(act):
    """(how far it reaches, the text to show)"""
    build = {"api": api_card, "push": push_card}.get(act["name"]) or (local_card if act["name"] in GIT_LOCAL else gh_card)
    level, icon, title, rows = build(act)
    return REACH[level], draw(level, icon, title, rows)


def plain_card(name, error):
    """When the details could not be read, the question still has to look serious."""
    return REACH[CRITICAL], draw(CRITICAL, "🚨", name.upper(), [("Ojo", f"No he podido leer los detalles ({error})"),
                                                                ("", "Mira bien el comando antes de decir que sí")])
