# 🖱️ Physical pointer crossing between displays (Strait)

macOS moves the pointer between displays in **points**, the logical grid of System Settings →
Displays → Arrange. A point is a different physical size on each display, so the pointer leaves one
panel and enters the next at the wrong height, and can cross where no panel is physically beside it.
[Strait](https://github.com/seiry/strait) (MIT, free, no licence or trial) routes each crossing by
the panels' real size and position in millimetres instead.

This file is the reference for that setup: what it fixes, how it was calibrated, what was tried and
dropped, and how to restore it. The install and update steps are in
[NEW-MACHINE.md](NEW-MACHINE.md#7-physical-pointer-crossing-strait).

---

## The problem, in numbers

The desk has a vertical 27" 4K panel on the left, a horizontal one on the right, and a 14" MacBook
Pro under the horizontal one, all three meeting at one corner. Each keeps the scaling that reads
well on it:

| Display | Logical size | Visible area (from the panel spec) | Density |
|---------|--------------|------------------------------------|---------|
| 27" 4K, horizontal | 1920 × 1080 pt | 596.7 × 335.7 mm | 3.22 pt/mm |
| 27" 4K, rotated 90° | 1080 × 1920 pt | 335.7 × 596.7 mm | 3.22 pt/mm |
| MacBook Pro 14" | 1512 × 982 pt | 302.4 × 196.4 mm | 5.00 pt/mm |

The laptop has about 1.56 times as many points per millimetre. Under the horizontal panel it spans
1512 points in Arrange but only about 966 of the panel's points physically, so the pointer came down
in the wrong column, or through a stretch with nothing below it. Beside the vertical panel the error
grew with the height of the crossing and changed sign along the edge: a scale difference, not an
offset, which is why moving a display in Arrange could never fix it.

The visible area comes from the panel spec (pixels × pixel pitch: 0.1554 mm for the 4K panels, 254
ppi on the laptop). EDID reports 598 × 341 mm for the 4K panels, which a tape measure confirmed was
off.

## The setup

- **Strait**, installed by `strait-update`: for now a release built here with one temporary
  patch, see [The temporary patch](#the-temporary-patch).
- **Arrange left as it is.** Strait works with the normal arrangement. Nothing else changes in
  System Settings.
- **The layout** in `~/Library/Application Support/Strait/config.json`, kept in the private repo
  because it names each display by UUID.
- **Accessibility** granted to Strait, the one permission it needs. Its event tap has to change
  where a pointer event lands.

### The temporary patch

Strait carries a diagonal move across the gap between two panels at the move's slope, and reads the
slope from the last pointer report alone. On a slow move that report is a pixel or two, so one stray
sideways pixel reads as 45° and the entry shifts by the whole gap. Across the 27 mm under the
horizontal panel that measured **up to 54 mm**, on exactly the slow, aimed moves where it shows most.

`scripts/strait/patches/0002-slope-over-speed-window.patch` takes the slope from the motion of the
last 50 ms instead, crosses straight when that motion is under 3 mm, and treats slopes up to 0.2 as
straight. Measured with slow, jittery moves: 0.3 mm. Fast diagonal flicks still carry across.
`0001-build-without-xcode.patch` only lets the app compile with the Command Line Tools.

While that directory holds a patch, `strait-update` downloads the release's source, applies the
patches, builds it, puts the binary into the official app bundle and signs it with a local
certificate. The certificate lives in a keychain of its own (`~/Library/Keychains/strait-signing.keychain-db`,
its password beside it in `strait-signing.password`), created on the first patched install, so the
Accessibility grant survives every later rebuild. A patch that no longer applies stops the run
before the installed app is touched.

It is meant to go away: the fix is proposed upstream in [seiry/strait#2](https://github.com/seiry/strait/issues/2). Once a release includes it, delete both
patches, run `strait-update`, and it installs the official build again. Grant Accessibility once
more then, because the official build is signed ad hoc.

### The calibrated layout

Origin at the top left of the laptop's visible area, y down, millimetres. These are the numbers to
type into Strait's editor if the file is ever lost or the UUIDs change:

| Display | x | y | width | height | Bezels (top, right, bottom, left) |
|---------|---|---|-------|--------|-----------------------------------|
| MacBook Pro 14" | −2.5 | −2.3 | 303.9 | 207.0 | 7.2, 6.5, 6, 0 |
| 27" 4K, rotated | −338.2 | −398.0 | 335.7 | 596.7 | 7, 0, 7, 7 |
| 27" 4K, horizontal | 0 | −365.2 | 596.7 | 335.7 | 7, 7, 20, 2.5 |

Options: `crossBackDelay` 0.05 s (Strait's default of 0.25 s made the pointer feel stuck when moving
back and forth across an edge). Everything else is at its default.

Two of these numbers are not physical on purpose:

- **The laptop is 207 mm tall, not 196.4.** It sits closer to the chair than the monitors and its
  lid leans back, so from the seat it looks about 5 % larger. The layout follows what the eye sees,
  which is what the pointer has to match. The width barely changes, because the lid's top edge is
  about as far away as the monitors.
- **The vertical panel is 12 mm further right than it really is.** That closes the gap between it
  and its two neighbours. Strait carries a diagonal move across a gap at its slope, and reads the
  slope from a single pointer report, so on a slow move one stray pixel sideways became a shift of
  the whole gap. Without a gap there is nothing to carry. Only the horizontal edges can be treated
  this way: the 27 mm under the horizontal panel cannot be closed without breaking the other two
  edges.

### How it was calibrated

1. Measured with a tape: the offsets between the visible areas at each shared edge (labelled A to
   G in the session), plus one cross-check measurement that showed where the small errors were.
2. Drew guide lines at identical physical positions on all three displays, from Strait's own
   config, and took a photo from the seat. Each broken line gave its offset in pixels, turned into
   millimetres with the known spacing between lines. One round fixed the laptop's left shift
   (2.5 mm), the horizontal panel's height (3.5 mm) and the laptop's apparent size.
3. Checked with synthetic pointer moves that Strait lands exactly where the model says (to 0.1 mm),
   so any error left is in the model, not in Strait.

Redo step 2 if a monitor arm moves. The photo has to be taken from the seat, at eye height: from
anywhere else, the perspective is wrong for the laptop.

## Other machines and other displays

- **Laptop alone:** with one display there is nothing to cross, and Strait leaves the pointer to
  macOS.
- **Plugging in or unplugging, sleep:** Strait listens for display reconfiguration and rebuilds its
  layout. Known displays are recognised by UUID.
- **A display it has never seen** (an office monitor): Strait adds it with the physical size the
  display reports and places it where Arrange puts it. Usually good enough as it is. Adjust it in
  Strait's editor, or switch Strait off from its menu bar icon.
- **A new Mac:** the external panels usually keep their UUIDs, the built-in display does not. Strait
  adds the new laptop panel with an estimated size, so type in its row from the table above.

## Known limitations

- **A one-frame flash at a crossing.** macOS moves the pointer to its logical position before
  Strait's correction lands, so for one frame the pointer shows where macOS would have put it. Only
  noticeable when looking for it.
- **Slow crossings of the 27 mm gap** under the horizontal panel land up to 54 mm off with the
  official build. The temporary patch above brings that to 0.3 mm.
- **The official build needs the Accessibility grant again after each update**, because releases are
  signed ad hoc and macOS ties the grant to the signature. A patched build is signed with the local
  certificate and keeps it. `strait-update` opens the pane whenever a new grant is needed.

The first two are Strait's to fix, and are reported upstream with the measurements above in [seiry/strait#2](https://github.com/seiry/strait/issues/2).

## What was tried and dropped

| Option | Why not |
|--------|---------|
| Changing resolutions until the densities match | Gives up the scaling that reads well on each display, which was the constraint |
| Displace | Edge mapping without millimetres, and the cursor features are in the paid Pro tier |
| Crisp | Free, but its *Cross Unaligned Edges* only moves the pointer to the nearest point of the other display, with no physical scaling |
| MousePortal | Free, but proportional in points along portals drawn by hand, not in millimetres |
| BetterDisplay | Nothing about pointer crossing in its free tier |
| CursorBridge | Does the same as Strait in its *Physical size* mode, but was four commits from one day, with no releases |
| Hammerspoon | Lua callbacks on the main thread are a poor fit for a pointer tap, and it would mean writing what Strait already is |
| A fork of Strait with several fixes | Also covered the corner-only arrangement below and a few edge cases. Too much to keep in step with upstream, so only the slope fix stayed, as a temporary patch |
| Displays touching at a corner only in Arrange | Removes the one-frame flash, because macOS then crosses nothing by itself. But with Strait not running the pointer was walled into one display, and dragging a window against the artificial edges set off macOS window tiling |

## Turning it off

Quit Strait from its menu bar icon, or remove `/Applications/Strait.app`. Arrange was never changed,
so macOS behaves exactly as before.
