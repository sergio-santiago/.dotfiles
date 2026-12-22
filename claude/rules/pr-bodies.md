# PR bodies

How I want the body of a pull request to look. This sets the look, not the sections: those depend
on the task (a bug needs its cause and its fix, a one-line change does not need three diagrams).

- **Readable with no context.** Open with a single box, before any heading: a GitHub alert
  `> [!TIP]` with the problem and the solution, without jargon. No label in front («En pocas
  palabras:», «Resumen:»): the light bulb already says it is the summary. A second paragraph in
  the same box says who notices the change and when. Link the task right below it. No other box
  next to it
- **An emoji on every section heading**, a different one each time within the same PR
- **Show before telling.** The real output, a before and after (`diff` block), a diagram or a
  table, whichever explains that part best. Short paragraphs around them, never a wall of text
- **Mermaid diagrams with colours that mean something**, through `classDef` with fill, stroke and
  text colour so they read in light and dark: orange for what the PR adds, grey for what was there,
  blue for information, green and red for what goes through and what stops. Short labels
- In a left-to-right diagram, end with an invisible node (`X ~~~ Z["....."]`, class with
  `fill:none,stroke:none,color:transparent`), or the zoom buttons of GitHub cover the last box
- **Several PRs of one task share the same map**, with the current one highlighted and links to
  the others
- **End with what a reviewer needs**: the decisions with their reason, what was tested and its
  result, and where to start reading
- **In proportion to the change.** A small PR gets a small body: the box, the before and after and
  little else
- Look at it on GitHub after publishing it, diagrams included

If the repository has its own format or language for PRs, that one wins.
