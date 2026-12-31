# Backlog

Everything known and not yet done. `AGENTS.md` holds the decisions that
govern how these are built.

## Where it stands

The port is done: engine, document, window, 3D view, export, both languages.
Since then the app has gone past the web version: real plots from open data,
outlines of any shape, pipes and cables with their bills, vertical beds.

Rules by country (`RegulatoryRegion`): a general set, Russia, Germany,
Spain and the United States. Each starts from the general rules and overrides
some by id. They are planning guidance. Russia's are SP 53.13330, for a garden
plot; the 6 to 15 m between buildings in SP 4.13130 are for neighbours and not
for one plot, and are left out. American ones differ by county, and a German
or Spanish setback really depends on height and on the municipality. Any other
country gets the general set.

## Known engine wrinkles

- Separation rules are enforced as scoring penalties, not filters (only
  `hard` ones filter), so a plan on a plot too small for its program still
  ships with real violations — correctly reported, but present. `Settling`
  goes over plots under 120 ares again and leaves few of them: on six ares it
  is how near the hens are. Making more of them hard trades that for unplaced
  items; the sweep in `SeparationQualityTests` is the place to test any change.
- Adjacency rules now also measure between footprints, which is right for a
  cable or a path run but was never separately verified against the frozen
  app's intent.

## Rough figures

- Tariffs for power and water are one household price a country, spring 2026;
  water outside the US and the EU average is an estimate.
- Gas is the household price of 2026 where a source has one; for Kazakhstan,
  Poland, Canada and the United States it is an estimate, and so is firewood
  outside the United States, Germany, France, Poland and Russia. Heat is for a
  house insulated as new ones are.
- How a year of sun falls on the months is a table by latitude from satellite
  means: a foggy valley or a mountain wall is not in it. How much of its own
  power a house uses by day (two fifths, nearly all with a battery) is one
  figure for everybody.
- Sun on the panels is NASA POWER's irradiance on a plane tilted by the
  latitude, less a fifth for losses. A roof that faces elsewhere gets up to a
  fifth less, by its bearing alone.
- The words of a description are matched to lists, in English and Russian. A
  town that is not among the 128 is not recognised by name; its address or
  coordinates are.
- Hay is 4.5 tonnes a hectare in two cuts, a woodlot 7 stacked cubic metres a
  hectare a year once grown, whatever the soil and the climate.
- What a thing costs to build is a general table times an index of the
  country. A septic tank and a sauna in Russia, and a septic system in the
  United States, go by asking prices of 2026: `CostData.local`.
- The calendar goes by monthly means. It knows the climate, not the year.
- A bed in shadow loses half as much of its crop as it has of shadow, and the
  shadow is that of noon at the equinox. Ground panels lose more. What stands
  outside the plot shades nothing.
- Food is worth what shops ask in the United States in November 2026, times an
  index of the country, which outside it is an estimate. Nobody's hours are
  counted.
- Heating is for a floor of the size on the plan at 20 °C, lit on days colder
  than 8 °C. Insulation is one of three words.
- What a building on the map is, is guessed by its size.
- Frost is worked out from monthly means, for bare ground without snow or
  heating. Permafrost is recognised and left to an engineer.
- Heights come on a grid of several metres. A ditch or a terrace on the plot
  itself will not be on it.
- Prices and upkeep of fences are one figure a kind, before the region's
  factor. How tall or how solid a fence may be is up to local rules; the app
  only reminds of them.
- The boundary comes from a land register where one answers without a key:
  `LandRegister`. The Russian one does not, and Poland's could not be tried.
  An extract gives a local grid, whose place on the Earth is not worked out:
  the shape is exact, its address takes it as far as the house or the village,
  and the user drags it the rest of the way.

## Deferred

- The app is signed for this Mac only: notarising needs a paid developer
  account, and without it the first launch goes through System Settings. The
  release does it by itself once the five secrets named in `release.yml` are
  set; that part has never been run.
- iPad: separate input model, separate panel layout.
- Free-text brief parsing and rationale phrasing via an LLM (`PRD.md` §9.5
  still describes this as V2).

## `PRD.md` amendments

The spec has drifted from the product and needs a pass:

- §3.2 and §11 list terrain/contour modelling and cost estimation as
  non-goals. Both shipped in the web app, and both are in scope for the port.
  Image-trace boundary import is likewise built and unlisted.
- §B names the web stack as the recommended one. It describes the frozen
  implementation, not the target.
- §5.4 FR-17 (recompute on every structural edit) and §14 (a single
  canonical "plan changed" event) describe what the derived-state decision
  actually delivers; the web implementation never met them.

## Frozen web app

Found during the audit, catalogued so the port does not repeat them. Not
being fixed in `src/`.

**Data integrity**

- `generate()` (`state/projectStore.ts:358`) replaces every variant. Undo
  cannot recover the loss — history lives inside the discarded variants — and
  the 600 ms autosave overwrites the stored copy immediately. Same for
  `regenerateVariant`.
- Analytics and warnings recompute only from object mutators, so changing the
  brief, the plot size, or the boundary leaves stale numbers and stale
  warnings on screen.
- `persistence.ts:26` serialises every variant's 40-deep history into
  `localStorage`, and swallows the quota error, so autosave dies silently.

**Geometry the port deliberately diverges from**

Both are wrong in `src/`, both are reachable from the UI, and neither is
covered by a test — which is how they survived. The Swift implementations are
correct and say so at the call site; fixtures avoid the affected inputs so the
divergence cannot mask a genuine porting error.

- `buildLShapeBoundary` (`engine/plotShapes.ts:30`) builds the `sw` case as a
  `notchWidth × (height - notchHeight)` bite out of the *north*-west. A 60×45
  plot with a 20×15 notch comes out at 2100 m² instead of 2400, with the
  missing corner on the wrong side. The other three corners are right.
- `resizeFromCorner` (`engine/geometry.ts:195`) offsets the new centre by
  `-cornerSign`, walking away from the corner being dragged. Dragging the
  bottom-right of an 8×4 at (10,10) out to (20,16) lands the rect at corners
  (-8,0)…(6,8): it flies up and left, and the corner meant to stay pinned
  becomes the opposite one. Every resize in the web app does this.

**Missing and dead**

- No way to add an object: the store has `duplicateObjects` and no
  `addObject`, and `OBJECT_LIBRARY` is never presented as a catalog.
  `parseEditCommand` (`engine/editCommands.ts:62`) builds its vocabulary from
  types already placed, so the quick-edit route is closed too.
- `layerLocked` is toggled and never read — the layer lock button does
  nothing.
- Deleting a locked object clears the selection and does nothing else, with
  no feedback (`projectStore.ts:416`).
- `copyObjectToActive` returns silently on collision (`:501`) instead of
  showing it and offering a nudge.
- Overlap warnings compare AABBs of rotated objects, reporting overlaps that
  are not there.

**Interaction and presentation**

- Zoom scales the SVG's `width`/`height` inside an `overflow-auto` div: it
  anchors top-left, and there is no wheel zoom, drag pan, fit-to-screen, or
  zoom-to-selection.
- North arrow and scale bar are drawn in world coordinates and scroll off
  screen, against §10.
- Panels are a fixed 288 px, neither collapsible nor resizable; §7.1 promised
  a collapsible left panel.
- Theme is not persisted (locale is), and the selected planning mode is local
  component state, lost on reload and absent from the toolbar.
- After "new project" there are no variants: the canvas reads "no layout" and
  the only Generate button sits at the bottom of a long scrolling panel.
- Undo/redo are never disabled, and no shortcut help exists.
- Rationale mode draws 0.55 m text truncated at 57 characters with no
  collision avoidance.
- Marquee selection tests object centres and catches objects on hidden
  layers.
- SVG objects are neither focusable nor labelled, and active states are
  carried by colour alone.
- Quick-edit commands match English labels only, in a UI translated into five
  languages.
