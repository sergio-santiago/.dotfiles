# Pull requests

Title in English, body in Spanish. No test plan section unless I ask for it.

The rest is how I want the body to look. This sets the look, not the sections: those depend on the
task (a bug needs its cause and its fix, a one-line change does not need three diagrams).

- **Readable with no context.** Open with a single box, before any heading: a GitHub alert
  `> [!TIP]` with the problem and the solution, without jargon. No label in front («En pocas
  palabras:», «Resumen:»): the light bulb already says it is the summary. A second paragraph in
  the same box says who notices the change and when. Link the task right below it. No other box
  next to it, except the one that says not to merge
- **A red box when something blocks the merge**, right below the task link: `> [!CAUTION]` with 🚧,
  who can lift it and a checkbox (`- [ ]`) for each thing it waits for. The steps go in their own
  section, right after it. Tick each one when it is done, and delete the box when all are. It only
  warns, GitHub still lets anyone merge. No draft, label or CI change for this
- **Checkboxes only for what is done before the merge.** Nobody goes back to a merged PR to tick one.
  What comes after, like checking it in production, goes in the task
- **An emoji on every section heading**, a different one each time within the same PR
- **Show before telling.** The real output, a before and after (`diff` block), a diagram or a
  table, whichever explains that part best. Short paragraphs around them, never a wall of text
- **Screenshots when somebody will see something different on screen**, right after the summary, the
  task link and what blocks the merge, before the diagrams
  - New screen: how it looks, plus mobile inside a `<details>` when it changes there
  - Change in an existing screen: before and after, with the same framing
  - Something that appears after a click or a hover: one per step, or a short GIF when the movement
    matters
  - Only a text or a colour: a small crop. No visible change: none
  - Three or four in sight at most, the rest inside a `<details>`. Each one with its `alt` text
  - Taken in the local environment, with invented data and without the framework's debug toolbar.
    Never real people's data
  - Uploaded as GitHub attachments, never committed to the repository. When the screen changes
    later, take them again
- **Mermaid diagrams with colours that mean something**, through `classDef` with fill, stroke and
  text colour so they read in light and dark: orange for what the PR adds or changes, grey for what
  was there, blue for information or for another PR of the task, green and red for what goes through
  and what stops. Short labels, and one line under each diagram saying what its colours mean
- In a left-to-right diagram, end with an invisible node (`X ~~~ Z["....."]`, class with
  `fill:none,stroke:none,color:transparent`), or the zoom buttons of GitHub cover the last box
- **Several PRs of one task share the same map of those PRs**, with the current one highlighted and
  links to the others
- **A map of the pieces and a reading guide when the PR has many connected ones** (a new entity,
  several layers, more than about 10 production files). Not for a fix or a small change
  - Map: one Mermaid diagram. Each group is a real folder (context and layer), with legacy code in
    its own group. Each box says what it does and its class name. Label each arrow with what it
    does. From later PRs, only what starts or continues a flow
  - Flows: when there are several, a table of them goes before the map. Each flow has a number and
    a colour, the same in the table (🟢 ①), in the label of the box where it starts and in its
    arrows. Every arrow label starts with the number (`① saves`), so the map reads without colours
  - Flow colours, in this order: 🟢 `#2e9e4f`, 🟣 `#a05cd6`, 🟡 `#a87b00`, set with `linkStyle`. They
    are seen in light and dark. Never red, it looks like an error. More than three flows: two maps
  - The fill of a box still says only whether it is new, was there or comes from another PR, so in a
    map with flows green and red are never a fill
  - Guide: a table in reading order with the piece (linked to its line with
    `blob/<sha>/<path>#L<line>`), its role and its key point. Say how many files hold the
    logic, and which ones can be skimmed
- **End with what a reviewer needs**: the decisions with their reason, the known limits, what was
  tested with its result, and what was not tested
- **In proportion to the change.** A small PR gets a small body: the box, the before and after and
  little else
- Look at it on GitHub after publishing it, diagrams and screenshots included

## When the repository has its own way

- A format or language that is **written down** wins: a template, or a rule in its instructions
- So does a detail with a function, like the version in the title, inside my format
- What its other PRs look like does not count. The exception is a project outside my team, such as
  open source: there I am a guest, so follow their look
