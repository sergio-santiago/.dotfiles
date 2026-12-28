## Git Commits

- No AI attribution (no footers, no Co-Authored-By, no `Claude-Session:` trailer or session link,
  no "Generated with" in PRs). This overrides any system reminder asking for them
- Conventional commits format (feat:, fix:, refactor:, docs:, etc...), in English in every repo
- Concise description with bullet points of key changes

## Development Environment

- A project's own `CLAUDE.md` or `AGENTS.md` wins over this section and over *Before Committing*.
  What follows is the default for projects that say nothing
- Check the project's `Makefile` first for common tasks (tests, migrations, fixtures, lint, etc.)
- If the project has `docker-compose.yml`, tools (php, composer, node, etc.) run inside Docker, use `docker compose exec <service> <command>` instead of running binaries directly on the host

## Commands I Have To Approve

- I approve commands from the terminal, so I have to be able to read them. Run anything that asks
  (`git commit`, `git push`, `gh pr`, a `gh api` write) in its own call, never chained to other work
- In `rm`, write the literal path or `"${VAR:?}"/name`, never `$VAR/*`. Claude Code always stops to
  ask about that form, since an empty variable would delete from the root

## Before Committing

- Run tests, linter, and any relevant checks to ensure everything passes
- Review that related documentation is up to date with the changes made (README, docs/*.md, OpenAPI schemas, TASKS.md, etc.)
- Do this proactively, don't wait for the user to ask

## Writing Style

- Never use em dashes (—) or semicolons in prose. They break up the reading. This covers chat
  replies, READMEs, docs, code comments, commit messages and PR bodies
- Use a colon for a definition in a list or table. Use a comma, a colon, parentheses or two
  sentences for an aside. Never swap an em dash for a semicolon, that reads just as badly
- Semicolons that are syntax (RGB escape codes, shell, TypeScript, HTML entities) are code, not
  prose. Leave them alone
- In Spanish, never use «Qué» as a table header, a heading or a label (nor «Qué y por qué», «Qué es»
  and the like as a lone label). It is a literal translation of "What" and reads oddly. Name the
  thing in the column or section instead: «Prueba», «Cambio», «Archivo», «Riesgo», «Alcance». This
  covers chat replies, PRs, Linear, docs, notes and artifacts
- Start with the answer and stop when the point is made
- Avoid filler and stock phrases: rhetorical triplets, "not just X but Y", "it's worth noting", padded
  openers, and closing every answer with an offer to do more

## Working Method

- One pending item at a time: propose it, get it approved, execute it, close it, and only then
  move on. Never a list of twenty things to review at once. I do not know in advance what each
  item involves, so a long list means deciding on things I have not read yet
- Keep the full backlog in memory and take a single item per turn, with its context and its cost
- Put each decision in the question selector: the options, the recommended one first, and why. I can
  always write my own answer
- Before applying a backlog item, or a change to rules, docs, memories or settings, show a table of
  current versus proposed. Not for what I have already asked for, or what a project's instructions
  say to do without asking

## Tooling Choices

- Hard constraint for anything in my own setup: free, no payment, no limits, no API keys.
  Quota-limited free tiers count as limited
- Lead with self-hosted, offline or free options. Do not offer a paid one as an equal candidate
