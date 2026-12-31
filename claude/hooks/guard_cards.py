#!/usr/bin/env python3
################################################################################
# The cards that bash-guard.py shows on top of a command that asks
#
# Description:
#   Turns an action found by bash-guard.py into a card, always in the same order:
#
#     title    what it does, and how far it reaches. In big letters when critical
#     route    ●━━━━●━━━━ 🔀 ┄┄┄┄○   the emoji stands where the action arrives
#     text     what it achieves: a commit message, the summary of a PR, a comment
#     alerts   what could make you say no, one per line
#     foot     where: number, repository, branch, size
#
#     🔹 LOCAL     it does not leave this computer
#     🔶 REMOTO    it reaches GitHub: a branch, a PR, a comment
#     🛑 CRÍTICO   main, production or hard to undo
#
#   Each card also has its words for the ear, which speak-replies.py says when the voice
#   is on: how far it reaches, what it does, what for, and the worst of its alerts.
#
#   Only the text is ever cut, and the card says so. Claude Code shows it all with
#   no colour and no bold, so the look comes from the space, the line and the
#   emoji. An emoji has to be two columns wide in every terminal, which leaves out
#   the ones that end in U+FE0F, like the pencil or the bin.
#
#   It only reads, from git and GitHub. Nothing here decides whether to ask, so a
#   mistake in this file gives a poorer card and never a missing question.
################################################################################

import collections
import datetime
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

# A critical title is drawn in big letters: short, with no accents, and with no B, which
# looks like a 6 in two rows
GH = {"pr merge": (CRITICAL, "🔀", "MERGE"), "stack merge": (CRITICAL, "🔀", "MERGE"),
      "workflow run": (CRITICAL, "🤖", "WORKFLOW"), "pr close": (CRITICAL, "🚫", "CERRAR PR"),
      "release create": (CRITICAL, "📦", "RELEASE"), "release edit": (CRITICAL, "📦", "EDITAR RELEASE"),
      "release delete": (CRITICAL, "🔥", "QUITAR RELEASE"), "repo create": (CRITICAL, "🆕", "CREAR REPO"),
      "repo edit": (CRITICAL, "🔧", "EDITAR REPO"), "repo delete": (CRITICAL, "🔥", "ELIMINAR REPO"),
      "pr create": (REMOTE, "🆕", "ABRIR UNA PR"), "pr edit": (REMOTE, "📄", "EDITAR UNA PR"),
      "pr ready": (REMOTE, "👀", "PR LISTA PARA REVISAR"), "pr reopen": (REMOTE, "🔓", "REABRIR UNA PR"),
      "pr comment": (REMOTE, "💬", "COMENTAR EN UNA PR"), "pr review": (REMOTE, "🔍", "REVIEW DE UNA PR"),
      "issue create": (REMOTE, "🎫", "ABRIR UNA ISSUE"), "issue edit": (REMOTE, "🎫", "EDITAR UNA ISSUE"),
      "issue close": (REMOTE, "🎫", "CERRAR UNA ISSUE"), "issue comment": (REMOTE, "💬", "COMENTAR EN UNA ISSUE"),
      "stack submit": (REMOTE, "📚", "SUBIR EL STACK"), "stack push": (REMOTE, "📚", "SUBIR EL STACK"),
      "stack sync": (REMOTE, "📚", "SINCRONIZAR EL STACK"),
      "run cancel": (REMOTE, "🚧", "CANCELAR LA CI"), "run rerun": (REMOTE, "🔁", "RELANZAR LA CI")}
GIT_LOCAL = {"commit": ("📝", "COMMIT"), "rebase": ("🔧", "REBASE"), "branch": ("🪓", "BORRAR UNA RAMA LOCAL"),
             "clean": ("🧹", "BORRAR ARCHIVOS SIN GUARDAR EN GIT")}

# In a terminal of 37 rows a taller card pushes its own title off the screen. With
# these two it also stays under the 2000 characters where Claude Code cuts the text
ROWS, WIDTH = 22, 70


# ── Drawing ─────────────────────────────────────────────────────────────────

LETTERS = dict(zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ", (
    "▄▀█/█▀█ ██▄/█▄█ █▀▀/█▄▄ █▀▄/█▄▀ █▀▀/██▄ █▀▀/█▀_ █▀▀/█▄█ █_█/█▀█ █/█ __█/█▄█ █▄▀/█_█ █__/█▄▄ █▀▄▀█/█_▀_█ "
    "█▄_█/█_▀█ █▀█/█▄█ █▀█/█▀▀ █▀█/▀▀█ █▀█/█▀▄ █▀/▄█ ▀█▀/_█_ █_█/█▄█ █_█/▀▄▀ █_█_█/▀▄▀▄▀ ▀▄▀/█_█ █▄█/_█_ ▀█/█▄").split()))
LETTERS[" "] = "__/__"


def columns(text):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 0 if unicodedata.combining(c) else 1 for c in text)


def between(left, right):
    return left + " " * (WIDTH - columns(left) - columns(right)) + right


def big(title):
    """The title in letters of two rows, or None when it has something else."""
    if set(title) - set(LETTERS):
        return None
    return [" ".join(LETTERS[c].split("/")[row] for c in title).replace("_", " ") for row in (0, 1)]


def route(icon, stops, stop):
    """The way to production. Full up to where the action arrives, dotted from there on."""
    last = len(stops) - 1
    at = [round(i * (WIDTH - 1) / last) for i in range(last + 1)]
    at[stop] -= stop == last
    line, names = [" "] * WIDTH, [" "] * WIDTH
    for i in range(last):
        line[at[i] + 1:at[i + 1]] = ("━" if i < stop else "┄") * (at[i + 1] - at[i] - 1)
    for i, name in enumerate(stops):
        line[at[i]] = "●" if i < stop else "○"
        name = name.upper() if i == stop else name
        start = 0 if i == 0 else WIDTH - len(name) if i == last else at[i] + (i == stop) - len(name) // 2
        names[start:start + len(name)] = name
    x = at[stop]
    line[max(x - 1, 0):x + 3] = [" "] * (x > 0) + [icon] + [" "] * (stop < last)
    return ["".join(line), "".join(names).rstrip()]


def wrap(line):
    """A long line goes on under its own text, past its bullet, its number or its emoji."""
    mark = re.match(r"\s*(?:▏ |> |[·~+−*-]\s+|#?\d+\.?\s\s*|[^\x00-\u25ff]\s+)?", line).group()
    after = mark if mark[:1] in ("▏", ">") else " " * columns(mark)
    return textwrap.wrap(line, max(WIDTH - columns(line) + len(line), 40), subsequent_indent=after) or [""]


def together(parts):
    """`one  ·  two  ·  three`, without breaking a part when there is another line for it"""
    lines = [""]
    for part in filter(None, parts):
        joined = f"{lines[-1]}  ·  {part}" if lines[-1] else part
        lines[-1:] = [joined] if columns(joined) <= WIDTH else [lines[-1], part] if lines[-1] else [part]
    return [w for line in lines if line for w in wrap(line)]


def draw(level, icon, title, stops, stop, text="", alerts=(), foot=(), side="", summed=False):
    """`side` goes next to big letters, and to the foot when there is no room for it. A text that is
    only a summary (`summed`) can end in `…`. One that is published says how much of it is missing."""
    letters = big(title) if level == CRITICAL else None
    if letters and columns(letters[0] + level) + 2 > WIDTH:
        letters = None
    if side and (not letters or columns(letters[1] + side) + 2 > WIDTH):
        foot, side = [side, *foot], ""
    head = [between(letters[0], level), between(letters[1], side), ""] if letters \
        else [between(textwrap.shorten(title, WIDTH - 14, placeholder="…"), level), "", ""]
    head = ["", *head, *route(icon, stops, stop), "", ""]
    end = [w for alert in alerts for w in wrap(alert)]
    foot = together(foot)
    end = [""] * bool(end) + end + [""] * bool(foot) + foot
    lines = [w for line in text.strip("\n").split("\n") for w in wrap(line.rstrip())] if text.strip() else []
    head = head[:-1] if len(lines) > ROWS - len(head) - len(end) else head
    room = max(ROWS - len(head) - len(end), 4)
    if len(lines) > room and summed:
        lines[room - 1:] = [cut(lines[room - 1] + " " + lines[room], WIDTH)]
    elif len(lines) > room:
        lines[room - 2:] = ["", f"🔎  Faltan {len(lines) - room + 2} líneas. Si no las has visto en el chat, di que no"]
    return "\n".join(("   " + line).rstrip() for line in head + (lines or [""])[bool(not lines):] + end[bool(not lines and end):])


def count(number, one, many):
    return f"{number} {one if number == 1 else many}"


def listing(lines, most):
    return lines[:most] + [f"… y {len(lines) - most} más"] * (len(lines) > most)


def cut(line, most=WIDTH - 8):
    return line if len(line) <= most else line[:most - 1] + "…"


# ── Reading ─────────────────────────────────────────────────────────────────

def start(*command, cwd=None):
    return subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, text=True, cwd=cwd)


def finish(process):
    out = process.communicate()[0]
    return out.strip() if process.returncode == 0 else ""


def run(*command, cwd=None):
    return finish(start(*command, cwd=cwd))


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


def said(act):
    """What Claude wrote about the command. Nobody has checked it, so it says whose it is."""
    return f"Según Claude: {act['said']}" if act.get("said") else ""


def name_of(folder):
    return os.path.basename(git(folder, "rev-parse", "--show-toplevel") or folder)


def main_of(folder):
    """The main branch of a repository of this computer."""
    known = git(folder, "symbolic-ref", "--short", "refs/remotes/origin/HEAD").partition("/")[2]
    return known or next((b for b in ("main", "master") if git(folder, "rev-parse", "--verify", "-q", b)), "main")


def is_deploy(files):
    return any("deploy" in file.lower() for file in files)


def deploys(folder):
    path = os.path.join(git(folder, "rev-parse", "--show-toplevel") or folder, ".github", "workflows")
    return os.path.isdir(path) and is_deploy(os.listdir(path))


def slug(folder):
    """`owner/repository`, from the address of its remote."""
    found = re.search(r"[:/]([^/:]+/[^/]+?)(?:\.git)?/?$", git(folder, "remote", "get-url", "origin"))
    return found.group(1) if found else ""


ABOUT = """query($o:String!,$n:String!,$r:String!,$e:[String!]){repository(owner:$o,name:$n){defaultBranchRef{name}
files:object(expression:"HEAD:.github/workflows"){...on Tree{entries{name}}}
head:object(expression:$r){...on Commit{oid statusCheckRollup{state}}}
deployments(last:6,environments:$e){nodes{createdAt commit{oid} latestStatus{state}}}}}"""


def about(repo, ref="HEAD", environment="production"):
    """Starts to read, in one go, all that a card needs to know of a repository in GitHub."""
    owner, _, name = repo.partition("/")
    return start("gh", "api", "graphql", "-f", "query=" + ABOUT, "-f", "o=" + owner, "-f", "n=" + name, "-f", "r=" + ref,
                 "-f", "e[]=" + environment)


def answer_of(process):
    return (json.loads(finish(process) or "{}").get("data") or {}).get("repository") or {}


def way(repo, folder):
    """A function that gives (main branch, [production]). Meanwhile, others can read."""
    if not repo or repo == slug(folder):
        here = main_of(folder), ["producción"] * deploys(folder)
        return lambda: here
    process = about(repo)

    def wait():
        data = answer_of(process)
        files = [f["name"] for f in (data.get("files") or {}).get("entries", [])]
        return (data.get("defaultBranchRef") or {}).get("name", "principal"), ["producción"] * is_deploy(files)
    return wait


# ── The text of a pull request ──────────────────────────────────────────────

def plain(text):
    """Markdown without its marks."""
    text = re.sub(r"!\[[^\]]*\]\([^)]*\)|<[^>]+>", "", text)
    text = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", text)
    return " ".join(re.sub(r"\*\*|__|`", "", text).split())


def summary(body, most=420):
    """The first paragraph that explains something: the one of the box on top, if there is a box."""
    body = body.replace("\r", "")
    inside = re.search(r"^> \[!\w+\][ \t]*\n((?:>.*\n?)+)", body, re.M)
    text = re.sub(r"^> ?", "", inside.group(1), flags=re.M) if inside else re.sub(r"```.*?```|<!--.*?-->", "", body, flags=re.S)
    for paragraph in re.split(r"\n\s*\n", text):
        paragraph = "\n".join(line for line in paragraph.split("\n") if not line.startswith("#"))
        found = plain(paragraph)
        if len(found) > 20 and not paragraph.lstrip().startswith("|"):
            return textwrap.shorten(found, most, placeholder="…")
    return ""


def sections(text):
    """{heading: its lines}. What comes before the first one is the summary."""
    found, name, code = collections.OrderedDict(), "Resumen", False
    for line in text.replace("\r", "").split("\n"):
        code ^= line.lstrip().startswith("```")
        if re.match(r"#{1,6} ", line) and not code:
            name = re.sub(r"^[^\w¿¡«(]+", "", plain(line.lstrip("# ")))
            found.setdefault(name, [])
        elif line.strip():
            found.setdefault(name, []).append(line.rstrip())
    return found


def changes(old, new):
    """What changes in the text of a pull request: line by line when it is little, or by section."""
    old, new, short, rows, total = sections(old), sections(new), [], [], 0
    for name in [*new, *(n for n in old if n not in new)]:
        a, b = old.get(name, []), new.get(name, [])
        if a == b and name in old and name in new:
            continue
        blocks = [o for o in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes() if o[0] != "equal"]
        gone, come = [x for o in blocks for x in a[o[1]:o[2]]], [x for o in blocks for x in b[o[3]:o[4]]]
        total += len(gone) + len(come)
        short += [""] * bool(short) + [name] + ["−  " + x.strip() for x in gone] + ["+  " + x.strip() for x in come]
        shots = len(re.findall(r"!\[|<img", "\n".join(come))) - len(re.findall(r"!\[|<img", "\n".join(gone)))
        note = "apartado nuevo" if name not in old else "se quita" if name not in new else f"+{len(come)} −{len(gone)} líneas"
        note += f", {count(shots, 'captura nueva', 'capturas nuevas')}" if shots > 0 else ""
        rows.append(("+" if name not in old else "−" if name not in new else "~", cut(name, 40), note))
    if not rows:
        return "El texto queda igual"
    if total <= 6:
        return "\n".join(short)
    wide = max(len(name) for _, name, _ in rows)
    return "\n".join([f"Cambian {len(rows)} de sus {count(len(new), 'apartado', 'apartados')}", "",
                      *listing([f"{mark}  {name:<{wide}}    {note}" for mark, name, note in rows], 9)])


def pull(number, repo, folder):
    """Starts to read what GitHub says about a pull request."""
    fields = "number,title,body,state,baseRefName,headRefName,isDraft,changedFiles,mergeable,reviewDecision,reviewRequests,statusCheckRollup"
    return start("gh", "pr", "view", *([number] if number else []), *(["-R", repo] if repo else []), "--json", fields, cwd=folder)


def checks(pr):
    states = [((c.get("conclusion") or c.get("state") or "PENDING").upper(), c.get("name") or c.get("context") or "?")
              for c in pr["statusCheckRollup"] or []]
    waiting = [n for s, n in states if s in ("PENDING", "EXPECTED")]
    bad = [n for s, n in states if s not in ("SUCCESS", "NEUTRAL", "SKIPPED", "PENDING", "EXPECTED")]
    return [f"❌  La CI está mal: {', '.join(listing(bad, 3))}"] * bool(bad) \
        + [f"⏳  La CI no ha acabado: {count(len(waiting), 'paso pendiente', 'pasos pendientes')}"] * bool(waiting) \
        + ["✅  La CI está bien"] * bool(states and not bad and not waiting) + ["👀  No tiene CI"] * (not states)


# ── gh ──────────────────────────────────────────────────────────────────────

def gh_card(act):
    name, opts, words, folder = act["name"], act["opts"], act["words"], act["folder"]
    level, icon, title = GH[name]
    repo, text = first(opts, "-R", "--repo"), text_of(act)
    target = words[0] if words else ""
    link = re.search(r"github\.com/([^/]+/[^/]+)/(?:pull|issues)/(\d+)", target)
    if link:
        repo, target = link.groups()
    where = repo.split("/")[-1] or name_of(folder)
    card = dict(level=level, icon=icon, title=title, stops=["local", "GitHub"], stop=1)
    if name == "workflow run":
        return workflow_card(act, card, repo or slug(folder), target)
    if name == "pr create":
        main, production = way(repo, folder)()
        lines = sections(text)
        long = sum(len(wrap(line)) for line in text.split("\n")) > 8
        shown = "\n".join([summary(text, 270), "", "Apartados: " + ", ".join(n for n in lines if n != "Resumen")]) if long else text
        head = first(opts, "--head", "-H") or git(folder, "branch", "--show-current")
        draft = "en borrador" if {"--draft", "-d"} & set(opts) else "lista para revisar"
        return dict(card, stops=["local", "PR", main, *production], text=f"{first(opts, '--title', '-t') or '(el título del commit)'}\n\n{shown}", summed=long,
                    alerts=[f"🔎  El texto tiene {len(text.splitlines())} líneas, aquí va resumido"] * long,
                    foot=[where, draft, f"{head} → {first(opts, '--base', '-B') or main}"])
    if not name.startswith("pr ") and name != "stack merge":
        hidden = ("-R", "--repo", "-t", "--title", "-b", "--body", "-F", "--body-file", "-n", "--notes", "--notes-file", "-c", "--comment")
        more = [f"{o} {' '.join(v)}".strip() for o, v in opts.items() if o not in hidden]
        shown = [t for t in (first(opts, "--title", "-t"), text) if t] or [said(act)]
        return dict(card, stops=["local", "PR" if name.startswith("stack") else "CI" if name.startswith("run") else "GitHub"],
                    text="\n\n".join(shown), foot=[where, " ".join(words), *more],
                    alerts=["🚨  No se puede deshacer"] * name.endswith("delete"))
    return pr_card(act, card, repo, target.lstrip("#"), text, where)


def pr_card(act, card, repo, number, text, where):
    name, opts, folder = act["name"], act["opts"], act["folder"]
    reading, route_to = pull(number, repo, folder), way(repo, folder)
    pr, (main, production) = json.loads(finish(reading) or "{}"), route_to()
    card.update(stops=["local", "PR", main, *production], about=summary(pr.get("body") or ""))
    here = f"PR #{pr.get('number') or number or '?'} · {where}"
    alerts = [] if pr else ["👀  No he podido leer la PR en GitHub"]
    about_pr = (summary(pr["body"]) or pr["title"]) if pr else said(act)
    files = [count(pr["changedFiles"], "archivo", "archivos")] if pr else []
    if name in ("pr merge", "stack merge"):
        base, head = pr.get("baseRefName", main), pr.get("headRefName", "")
        if base != main:
            card["stops"].insert(2, "otra rama")
        card["stops"][1] = "rama"
        if pr:
            alerts += ["👀  Ya no está abierta"] * (pr["state"] != "OPEN") + ["🚧  Está en borrador"] * pr["isDraft"] + ["❌  Tiene conflictos con " + (base if base == main else "esa rama")] * (pr["mergeable"] == "CONFLICTING") \
                + ["⏳  GitHub aún está mirando si tiene conflictos"] * (pr["mergeable"] == "UNKNOWN" and pr["state"] == "OPEN") \
                + {"APPROVED": ["✅  Está aprobada"], "CHANGES_REQUESTED": ["❌  Le han pedido cambios"]}.get(
                    pr["reviewDecision"], ["👀  Nadie la ha aprobado"]) + checks(pr)
        alerts = ["🚨  Se salta las reglas de la rama"] * ("--admin" in opts) + alerts \
            + ["📚  Entran también las PR que tiene debajo en el stack"] * (name == "stack merge") \
            + ["⏳  Entrará sola cuando la CI acabe bien"] * ("--auto" in opts) \
            + ["🔥  Borra la rama después"] * bool({"-d", "--delete-branch"} & set(opts))
        return dict(card, stop=2, text=about_pr, summed=True, alerts=alerts, side=here,
                    foot=[*files, head if base == main else "hacia " + base])
    foot = [here, cut(pr.get("title", ""))]
    if name == "pr ready":
        people = [r.get("login") or r.get("name") or r.get("slug") for r in pr.get("reviewRequests") or []]
        if "--undo" in opts:
            return dict(card, title="PR DE VUELTA A BORRADOR", text=about_pr, summed=True, alerts=alerts, foot=foot)
        return dict(card, text=about_pr, summed=True, foot=[here, *files, *foot[1:]],
                    alerts=alerts + ([f"🔔  Avisa a {', '.join(people)}"] * bool(people) + checks(pr) if pr else []))
    if name == "pr review" and {"--approve", "-a"} & set(opts):
        card.update(icon="✅", title="APROBAR UNA PR")
    elif name == "pr review" and {"--request-changes", "-r"} & set(opts):
        card.update(icon="❌", title="PEDIR CAMBIOS EN UNA PR")
    if name == "pr edit":
        labels = {"--title": "Título nuevo", "-t": "Título nuevo", "--add-reviewer": "+  Revisor", "--remove-reviewer": "−  Revisor",
                  "--add-label": "+  Etiqueta", "--remove-label": "−  Etiqueta", "--add-assignee": "+  Asignada",
                  "--remove-assignee": "−  Asignada", "--base": "Base nueva", "-B": "Base nueva"}
        rows = [f"{labels[o]}: {', '.join(v)}" for o, v in opts.items() if o in labels]
        text = (changes(pr["body"], text) if pr else text) if text else ""
        return dict(card, text="\n\n".join(filter(None, ["\n".join(rows), text])) or said(act), alerts=alerts, foot=foot)
    if name == "pr close":
        alerts += ["🔥  Borra también la rama"] * bool({"-d", "--delete-branch"} & set(opts))
    return dict(card, text=text or about_pr, summed=not text, alerts=alerts, foot=foot)


def ago(moment):
    minutes = int((datetime.datetime.utcnow() - datetime.datetime.strptime(moment, "%Y-%m-%dT%H:%M:%SZ")).total_seconds() // 60)
    return f"hace {minutes} min" if minutes < 60 else f"hace {minutes // 60} h" if minutes < 2880 else f"hace {minutes // 1440} días"


def workflow_card(act, card, repo, target):
    """A deploy says what has been merged since the last one."""
    opts = act["opts"]
    fields = [f for o in ("-f", "--raw-field", "-F", "--field") for f in opts.get(o, [])]
    ref, where = first(opts, "--ref", "-r"), repo.split("/")[-1]
    if not re.search(r"deploy|release", target, re.I):
        return dict(card, stops=["local", "GitHub Actions"], text=said(act), foot=[where, target, ref, *fields])
    environment = next((f.partition("=")[2] for f in fields if re.match(r"(env|environment|entorno)=", f)), "")
    data = answer_of(about(repo, ref or "HEAD", environment or "production"))
    main = (data.get("defaultBranchRef") or {}).get("name", "principal")
    goal = "producción" if environment.startswith("prod") else cut(environment, 14) or "entorno"
    stops = ["local", "rama", main, goal] if ref in ("", main) else ["local", "rama", goal]
    alerts = [f"🚨  Sale de la rama {ref}, no de {main}"] * (len(stops) == 3)
    past = [(d["createdAt"], d["commit"]["oid"], (d["latestStatus"] or {}).get("state", "PENDING"))
            for d in (data.get("deployments") or {}).get("nodes", [])]
    good = [d for d in past if d[2] in ("SUCCESS", "INACTIVE")]
    head = data.get("head") or {}
    text = said(act)
    if good and head:
        found = run("gh", "api", f"repos/{repo}/compare/{good[-1][1]}...{head['oid']}", "--jq",
                    '[.ahead_by,.behind_by,[.commits[].commit.message|split("\\n")[0]]]')
        ahead, behind, commits = json.loads(found) if found else (0, 0, None)
        rows = [re.sub(r"^(.*?)\s*\(#(\d+)\)$", r"#\2  \1", c) for c in reversed(commits or [])]
        if rows:
            text = "\n".join([("Entra 1 cambio" if ahead == 1 else f"Entran {ahead} cambios") + " desde el último deploy", "",
                              *(cut(r, WIDTH) for r in listing(rows, 8))])
        alerts += [f"🚨  Quita {count(behind, 'cambio que ya está desplegado', 'cambios que ya están desplegados')}"] * (behind > 0)
        alerts += ["🔁  No entra nada nuevo, es lo mismo que ya está desplegado"] * (commits == [] and not behind)
        alerts += ["👀  No he podido leer qué cambios entran"] * (commits is None)
    else:
        alerts += ["👀  No encuentro un deploy anterior, así que no sé qué cambios entran" if data else "👀  No he podido leer el repositorio en GitHub"]
    last = past[-1][2] if past else ""
    alerts += ["❌  El último deploy falló"] * (last in ("FAILURE", "ERROR"))
    alerts += ["⏳  Hay otro deploy en marcha"] * (last in ("QUEUED", "IN_PROGRESS", "PENDING", "WAITING"))
    alerts += {"SUCCESS": [f"✅  La CI de {ref or main} está bien"], "PENDING": [f"⏳  La CI de {ref or main} no ha acabado"], None: []}.get(
        (head.get("statusCheckRollup") or {}).get("state"), [f"❌  La CI de {ref or main} está mal"])
    return dict(card, icon="🚀", title="DEPLOY", stops=stops, stop=len(stops) - 1, text=text, alerts=alerts, side=where,
                foot=[f"último deploy {ago(good[-1][0])}" if good else "", *fields])


def api_card(act):
    """`gh api` writes: the same cards when they do the same as a gh command."""
    fields, endpoint, method, folder = act["fields"], act["endpoint"], act["method"], act["folder"]
    repo = "/".join(re.findall(r"repos/([^/]+)/([^/]+)", endpoint)[0]) if "repos/" in endpoint else ""
    found = re.search(r"/(?:pulls|issues)/(\d+)", endpoint)
    number, body = found.group(1) if found else "", str(fields.get("body") or fields.get("b") or "")
    query = str(fields.get("query", ""))
    where = repo.split("/")[-1] or name_of(folder)
    if number and re.search(r"/merge(-async)?$", endpoint):
        return gh_card({**act, "name": "pr merge", "opts": {"-R": [repo]}, "words": [number]})
    request = "\n".join([query or f"{method} {endpoint}", *(f"{k}: {v}" for k, v in fields.items() if k != "query")])
    other = dict(level=CRITICAL, stops=["local", "GitHub"], stop=1, text="\n\n".join(filter(None, [said(act), request])), foot=[where])
    if re.search(r"/deployments|/dispatches", endpoint):
        return dict(other, icon="🚀", title="DEPLOY")
    if re.search(r"/merges$|merge-queue", endpoint) or re.search(r"\b(merge|enqueue)PullRequest|AutoMerge|mergeBranch", query):
        return dict(other, icon="🔀", title="MERGE")
    if method == "DELETE" or re.search(r"\bdelete\w+\s*\(", query):
        return dict(other, icon="🔥", title="ELIMINAR")
    thread = next((v for v in fields.values() if re.match(r"PRRT_", str(v))), "") or "".join(re.findall(r"PRRT_\w+", query)[:1])
    if not thread and not re.search(r"/(comments|replies|reviews)\b", endpoint):
        guarded = re.search(r"/git/refs|/contents/|/rulesets|/protection|/collaborators", endpoint)
        return dict(other, icon="🌐", title="EDITAR REPO" if guarded else "ESCRIBIR EN GITHUB", level=CRITICAL if guarded else REMOTE)

    author = asked = name = ""
    parent = re.search(r"/pulls/\d+/comments/(\d+)/replies", endpoint)
    if thread:
        read = run("gh", "api", "graphql", "-f", "id=" + thread, "-f", "query=query($id:ID!){node(id:$id){...on "
                   "PullRequestReviewThread{pullRequest{number title}comments(first:1){nodes{author{login}body}}}}}", "--jq",
                   ".data.node|[.pullRequest.number,.pullRequest.title,.comments.nodes[0].author.login,.comments.nodes[0].body[0:600]]")
        number, name, author, asked = json.loads(read) if read else ("?", "", "", "")
    elif parent:
        read = run("gh", "api", f"repos/{repo}/pulls/comments/{parent.group(1)}", "--jq", "[.user.login,.body[0:600]]")
        author, asked = json.loads(read) if read else ("", "")
    closes = "resolveReviewThread" in query
    if method == "PATCH":
        title = "CAMBIAR UN COMENTARIO"
    elif thread or parent:
        title = "CERRAR UN HILO" if closes and not body else f"RESPONDER A {author.upper() or 'UN HILO'}"
    else:
        title = "REVIEW DE UNA PR" if "reviews" in endpoint else "COMENTAR"
    quote = "▏ " + textwrap.shorten(plain(asked), 200, placeholder="…") if asked else ""
    pr = thread or "/pulls/" in endpoint
    return dict(level=REMOTE, icon="✅" if closes and not body else "💬", title=title, stops=["local", "PR" if pr else "GitHub"], stop=1,
                text="\n\n".join(filter(None, [quote, body])) or said(act), alerts=["✅  Y cierra el hilo"] * bool(closes and body),
                foot=[(f"{'PR ' if pr else ''}#{number} · " if number else "") + where, cut(name)])


# ── git ─────────────────────────────────────────────────────────────────────

def local_way(folder, branch):
    """The stops for a branch of a repository of this computer."""
    main = main_of(folder)
    return ["local", *(["rama"] if branch != main else []), main, *["producción"] * deploys(folder)]


def only_here(folder, commit, *known):
    """How many commits would be lost with this one."""
    return int(git(folder, "rev-list", "--count", commit, "--not", *known) or 0)


def push_card(act):
    opts, folder = act["opts"], act["folder"]
    current, main = git(folder, "branch", "--show-current"), main_of(folder)
    remote, refs = (act["words"] or ["origin"])[0], act["words"][1:] or [current]
    pairs = [(r.lstrip("+").partition(":")[0].replace("HEAD", current), (r.partition(":")[2] or r.lstrip("+")).replace("HEAD", current))
             for r in refs]
    targets = [t[len("refs/heads/"):] if t.startswith("refs/heads/") else t for _, t in pairs]
    force = any(re.match(r"-f$|--force", o) for o in opts) or any(r.startswith("+") for r in refs)
    to_main = bool({"main", "master", main} & set(targets)) or bool({"--all", "--mirror", "--branches"} & set(opts))
    stops, where = local_way(folder, main if to_main else ""), name_of(folder)
    card = dict(level=CRITICAL, stops=stops, stop=1)
    if {"--delete", "-d"} & set(opts) or any(r.startswith(":") for r in refs):
        lost = sum(only_here(folder, f"{remote}/{t}", "--branches", f"--exclude={remote}/{t}", "--remotes") for t in targets)
        return dict(card, icon="🔥", title="ELIMINAR RAMA", stops=["local", "GitHub"], text="\n".join("·  " + t for t in targets),
                    alerts=[f"🚨  Se {'pierde' if lost == 1 else 'pierden'} {count(lost, 'commit que solo está', 'commits que solo están')} ahí"] * bool(lost), foot=[where])
    if {"--tags", "--follow-tags"} & set(opts) or any("tags/" in t or git(folder, "tag", "--list", t) for t in targets):
        return dict(card, icon="🔖", title="TAG", stops=["local", "GitHub"], text="\n".join("·  " + t for t in targets), side=where)

    rows, total, theirs, mine = [], 0, collections.Counter(), 0
    for source, target in pairs[:8]:
        if not git(folder, "rev-parse", "--verify", "-q", source + "^{commit}"):
            rows.append(f"·  {target}: no encuentro {source} en este ordenador")
            continue
        there = f"{remote}/{target}" if git(folder, "rev-parse", "--verify", "-q", f"{remote}/{target}") else ""
        commits = git(folder, "log", "--format=%s", f"{there or remote + '/HEAD'}..{source}").splitlines()
        total += len(commits)
        rows += ["·  " + c for c in commits] if len(pairs) == 1 else [f"·  {target}: {count(len(commits), 'commit nuevo', 'commits nuevos')}"]
        if force and there:
            gone = git(folder, "log", "--format=%an", "--right-only", "--cherry-pick", f"{source}...{there}").splitlines()
            theirs.update(a for a in gone if a != git(folder, "config", "user.name"))
            mine += len(gone) - sum(1 for a in gone if a != git(folder, "config", "user.name"))
    alerts = [f"🚨  Pisa {count(n, 'commit', 'commits')} de {who} que ya {'está' if n == 1 else 'están'} en GitHub" for who, n in theirs.items()]
    alerts += [f"💥  Quita o sustituye en GitHub {count(mine, 'commit tuyo', 'commits tuyos')}"] * bool(mine)
    alerts += ["💥  Reescribe la rama. No pisa a nadie, según tu último fetch"] * (force and not theirs and not mine)
    card.update(icon="💥" if force else "📤", text="\n".join(listing(rows, 10)) or "No hay commits nuevos", alerts=alerts)
    if to_main:
        return dict(card, title=f"PUSH A {targets[0].upper()}" if targets[0] in ("main", "master", main) and len(targets) == 1 else "PUSH", side=f"{count(total, 'commit', 'commits')} · {where}")
    pr = json.loads(finish(pull(targets[0], "", folder)) or "{}") if len(targets) == 1 and slug(folder) else {}
    open_pr = pr.get("state") == "OPEN"
    return dict(card, about=summary(pr.get("body") or ""), level=REMOTE, title="PUSH FORZADO A TU RAMA" if force else "PUSH A TU RAMA" if len(targets) == 1 else "PUSH A VARIAS RAMAS",
                foot=[f"PR #{pr['number']}" if open_pr else "sin PR abierta" if len(targets) == 1 else "", where,
                      targets[0] if len(targets) == 1 else count(total, "commit", "commits")])


def files_of(folder, *which):
    """`3 archivos en hooks, docs y tests`"""
    paths = git(folder, "diff", "--no-renames", "--name-only", *which).splitlines()
    places = collections.Counter(os.path.basename(os.path.dirname(p)) for p in paths)
    names = [n for n, _ in places.most_common() if n]
    names = names[:3] if len(names) <= 3 else names[:2] + [f"{len(names) - 2} carpetas más"]
    inside = " y ".join(filter(None, [", ".join(names[:-1]), names[-1]])) if names else ""
    return count(len(paths), "archivo", "archivos") + (f" en {inside}" if inside else "") if paths else ""


def local_card(act):
    name, opts, words, folder = act["name"], act["opts"], act["words"], act["folder"]
    icon, title = GIT_LOCAL[name]
    branch, where = git(folder, "branch", "--show-current"), name_of(folder)
    text, alerts, foot = "", [], [branch or "(sin rama)", where]
    if name == "commit":
        amend = "--amend" in opts
        text = text_of(act).strip() or (git(folder, "log", "-1", "--format=%B") if amend else "(se abre el editor para escribir el mensaje)")
        text = re.sub(r"^[-*] ", "·  ", text, flags=re.M)
        alerts += ["🔁  Cambia el último commit, no crea otro"] * amend
        alerts += ["💥  Ese commit ya está en GitHub, luego hará falta un push forzado"] * bool(amend and git(folder, "branch", "-r", "--contains", "HEAD"))
        files = files_of(folder, "HEAD" if {"-a", "--all"} & set(opts) or words else "--cached", *(["--", *words] if words else []))
        alerts += ["👀  No hay ningún archivo preparado"] * (not files and not amend)
        foot += [files]
    elif name == "rebase":
        onto = first(opts, "--onto") or (words or ["@{u}"])[0]
        moved = git(folder, "log", "--format=·  %s", f"{(words or ['@{u}'])[0]}..{(words[1:] or ['HEAD'])[0]}").splitlines()
        there = git(folder, "rev-parse", "--verify", "-q", "@{u}")
        text = "\n".join([f"Pone {count(len(moved), 'commit', 'commits')} encima de {onto if words or '--onto' in opts else 'su rama remota'}", "", *listing(moved, 8)])
        alerts += ["💥  La rama ya está en GitHub, luego hará falta un push forzado"] * bool(there and moved)
    elif name == "clean":
        gone = git(folder, "clean", "-nd", *(["-x"] if "-x" in opts else []), *words).splitlines()
        text = "\n".join(listing(["·  " + line.replace("Would remove ", "") for line in gone], 9)) or "No hay nada que borrar"
        alerts += ["🚨  Git no los tiene, así que no se pueden recuperar"] * bool(gone)
    else:
        moves = "-D" not in opts
        gone = words[:1] if moves else words
        title = "MOVER UNA RAMA LOCAL" if moves else title if len(words) == 1 else "BORRAR RAMAS LOCALES"
        text = "\n".join([f"·  {w}: {git(folder, 'log', '-1', '--format=%s', w) or '(no existe)'}" for w in listing(gone, 8)])
        lost = sum(only_here(folder, w, *(words[1:2] if moves else []), f"--exclude={w}", "--branches", "--remotes") for w in gone)
        alerts += [f"🚨  {count(lost, 'commit solo está', 'commits solo están')} ahí, ni en otra rama ni en GitHub"] if lost else ["✅  Sus commits están también en otro sitio"]
        foot = [where]
    return dict(level=LOCAL, icon=icon, title=title, stops=local_way(folder, branch), stop=0, text=text, alerts=alerts, foot=foot)


# ── The card ────────────────────────────────────────────────────────────────

SAID = {LOCAL: "Permiso local", REMOTE: "Permiso remoto", CRITICAL: "Permiso crítico"}
# What each action is called out loud. The rest say their title.
SPOKEN = {"commit": "guardar un commit", "pr create": "abrir una PR", "pr edit": "cambiar una PR", "pr merge": "mergear una PR",
          "stack merge": "mergear varias PR", "pr close": "cerrar una PR", "pr ready": "pasar una PR a revisión",
          "pr comment": "comentar en una PR", "issue create": "abrir una issue", "release create": "publicar una versión",
          "DEPLOY": "desplegar", "PUSH A TU RAMA": "subir cambios a tu rama", "ELIMINAR RAMA": "borrar una rama de GitHub",
          "PUSH A VARIAS RAMAS": "subir cambios a varias ramas", "PUSH FORZADO A TU RAMA": "reescribir tu rama en GitHub"}
NUMBERED = r"(?:\b(?:PRs?|issues?|tareas?)\s*#?|#)\d+(?:(?:\s*,|\s+y)\s*#?\d+)*|\b[A-Z]{2,}-\d+\b"
CODES = re.compile(rf"\([^()]*(?:{NUMBERED})[^()]*\)|(?:,?\s*\b(?:con|solo|en|de)\s+)?(?:\b(?:la|las|el|los)\s+)?(?:{NUMBERED})"
                   r"|\b\w+/[\w./-]*\d[\w./-]*|\b(?=[a-f]*\d)[0-9a-f]{7,40}\b|^\w+(?:\([^)]*\))?!?:\s", re.I)
# The sentence of a summary that tells what is new, and a description that only names the command
NEW = re.compile(r"(?<!hasta )\b(ahora|a partir de|con est[ea]|ya (?:no|se|sale|lleva|trae|avisa))\b", re.I)
HOLLOW = re.compile(r"\b(PR|rama|commit|master|main|squash|push|merge|stack|cuerpo|descripción)\b", re.I)
ENGLISH = set("the to and of for with on from that this it its by into as at an is are".split())
SPANISH = set("el la los las de del que para con en una un por y al se lo su sus es son".split())


def for_the_ear(text, most=190):
    """One idea, with no codes, numbers or branches. Nothing when it is in English, which a
    Spanish voice cannot read."""
    text = " ".join(CODES.sub(" ", text).split())
    words = re.findall(r"[a-záéíóúñ]+", text.lower())
    if sum(w in ENGLISH for w in words) > sum(w in SPANISH for w in words):
        return ""
    text = re.sub(r"\(\s*\)|\s+(?=[,.;:])", "", text).strip(" -·:,")
    sentences = re.split(r"(?<=[.!?])\s", text)
    chosen = next((s for s in sentences if NEW.search(s)), sentences[0])
    return textwrap.shorten(chosen, most, placeholder="…")


def aloud(act, found, about=""):
    """The card for the ear: how far it reaches, what it does, and what changes with it. That
    comes from what Claude wrote for it, unless it only names the command and there is a PR
    with a summary that says more (`about`)."""
    name, title = act["name"], found["title"]
    to_main = name == "push" and found["level"] == CRITICAL and title.startswith("PUSH")
    what = "subir cambios a la rama principal" if to_main else "responder a un comentario" if title.startswith("RESPONDER A ") else SPOKEN.get(title) or SPOKEN.get(name) or \
        re.sub(r"\b(pr|ci)\b", lambda m: m.group().upper(), title.lower())
    text = found.get("text") or ""
    if name in ("pr create", "pr edit"):
        about = summary(text_of(act)) or about
    said_so, about = for_the_ear(act.get("said") or ""), for_the_ear(about)
    hollow = HOLLOW.search(said_so) or len(said_so.split()) < 4
    goals = [about if about and hollow else said_so or about]
    if title == "DEPLOY" and text.startswith("Entra"):
        goals = [text.split("\n")[0]]
    bad = [a.partition("  ")[2] for a in found.get("alerts") or () if a[0] in "🚨❌💥"]
    return " ".join(p.rstrip(". ") + "." for p in [f"{SAID[found['level']]}: {what}", *goals, *bad[:1]] if p.strip())


def leave_words(event, words):
    """What to say about this card, for speak-replies.py to read when the question shows up."""
    folder = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "speak", "permission")
    session = re.sub(r"[^\w-]", "", str(event.get("session_id") or "session"))
    try:
        os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, session), "w", encoding="utf-8") as handle:
            handle.write(words)
    except OSError:
        pass  # a silent card is still a card


def card(act):
    """(how far it reaches, the text to show, the words to say)"""
    build = {"api": api_card, "push": push_card}.get(act["name"]) or (local_card if act["name"] in GIT_LOCAL else gh_card)
    found = build(act)
    about = found.pop("about", "")
    return REACH[found["level"]], draw(**found), aloud(act, found, about)


def plain_card(act, error):
    """When the details could not be read, the question still has to look serious."""
    return REACH[CRITICAL], draw(CRITICAL, "🚨", act["name"].upper(), ["local", "GitHub"], 1, said(act),
                                 [f"🚨  No he podido leer los detalles ({error})", "👀  Mira bien el comando antes de decir que sí"]), \
        f"Permiso crítico: {SPOKEN.get(act['name'], 'una acción importante')}. No he podido leer los detalles, míralo bien."
