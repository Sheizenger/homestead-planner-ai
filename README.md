<p align="center"><img src="public/logo.svg" alt="Homestead Planner AI" width="96" height="96" /></p>

# Homestead Planner AI

Say what you want on your land, and get a plan of it in 3D: turn it, move
things about, and see what it would feed, use, need in work and cost. A macOS
app, in English and Russian.

<p align="center"><a href="docs/demo/homestead-demo.mp4"><img src="docs/demo/homestead-demo.webp" alt="The demo: a plan by a river, its gates and fences, the pipes under it, real hills, a plot of any shape" width="720" /></a></p>
<p align="center"><a href="docs/demo/homestead-demo.mp4">The same as a video</a> · each part on its own is in <a href="docs/demo">docs/demo</a>, listed in <a href="docs/demo/manifest.json">manifest.json</a></p>

## What it does

- **Plans from words.** "A house, a barn, goats and a garden by the river"
  becomes a layout that keeps the distances wells, drains and fires need. So
  does "15 ares near Tver, four of us, a house 8 by 10, no pool": sizes, towns
  and numbers in words are read, and what was understood is shown as you type.
- **On a real plot.** Paste a listing, a map link, coordinates or an address.
  The hills, roads, houses, woods and water around it come from open data, and
  so do the climate and the soil.
- **Any shape.** Take the outline from the land register or out of a file, or
  draw it on the map or on squared paper, type the lengths of the sides, mark
  where the road is.
- **Under the ground.** Water, garden water, drains and cables, laid below the
  frost of that very place, in a section you slide through the plot.
- **What stands already.** Buildings on the map are on the plan. Mark your own,
  lock what you like, and the next plan goes round them.
- **Stage by stage.** What to build first, what each stage costs at typical
  prices or your own, in what year there will be money for it, and what the
  place looks like in between.
- **By word of mouth or by hand.** "Move the sauna to the river, no pool" is
  done to the plan on screen; or drag things, pull them by a corner, measure
  with a tape. Several plans can be laid side by side.
- **Through the year.** Snow and lit windows, blossom, harvest, autumn leaves:
  pick the month and the hour.
- **What it adds up to.** Food, power month by month, water, heating, hours of
  work, the connection to ask for, a year of bills, the cost of building it and
  what it gives back, by the climate of that very place, with the grid or
  without, and what would make each better.
- **On paper.** A report with a site plan to scale, every side measured, the
  pipes, and a calendar of the year. The same drawing as DXF, the figures as a
  spreadsheet, the plan in 3D as a page for any browser.
- **Nothing is lost.** Earlier versions of every plan are kept, and a deleted
  one can be put back for a month.

## Getting it

Take the newest `.dmg` from
[Releases](https://github.com/Sheizenger/homestead-planner-ai/releases) and
drag the app to Applications. It needs macOS 15 or later, and it is not
notarised by Apple: the first time, allow it in System Settings → Privacy &
Security → Open Anyway. What changed is in [`CHANGELOG.md`](./CHANGELOG.md).

## Building it

Needs a Mac with Xcode 26.

```bash
./build_app.sh --run             # build and open
./build_app.sh --install --run   # put it in /Applications as well
./build_app.sh --self-check      # run every check first
```

## What is where

- `swift/Sources/HomesteadEngine`: the planner. Rules, placement, paths,
  figures. Pure Swift, tested on Linux.
- `swift/Sources/HomesteadCore`: the document and everything done to it.
- `Homestead/`: the window, in SwiftUI.
- `viewer/`: the 3D view, in three.js, bundled into one HTML file inside the
  app. After changing it: `cd viewer && npm ci && npm run build`.
- `docs/demo/`: the film above. `cd viewer && node film.cjs` shoots it again.
- `src/`: the web app this began as, below. Frozen, and kept as the reference
  the planner is tested against.

[`AGENTS.md`](./AGENTS.md) holds the decisions, [`BACKLOG.md`](./BACKLOG.md)
what is left. Distances, depths and costs are planning guidance, not permits
or quotes.

## Where the data comes from

Asked for only when you choose a real plot, by its coordinates and nothing
else: map © [OpenStreetMap](https://www.openstreetmap.org/copyright)
contributors, heights from
[Terrain Tiles](https://registry.opendata.aws/terrain-tiles/), weather from
[NASA POWER](https://power.larc.nasa.gov/), soil from
[SoilGrids](https://soilgrids.org/). An address goes to
[Nominatim](https://nominatim.org/) to be found. When you ask for the boundary,
the coordinates go to the land register of the country or the state, where
there is an open one: France, Spain, the Netherlands, Czechia, Switzerland,
Norway, Estonia, Slovenia; North Carolina, Vermont, Massachusetts, Connecticut,
New Jersey, Maine, Ohio, Wisconsin, North Dakota and Florida.

Everywhere else the outline can come from a file: an extract from the Russian
land register or its plan of a block, in XML or the ZIP it came in, GeoJSON,
KML, KMZ, GPX, GML, or rows of coordinates. A paper that gives a local grid has
the shape right and says nothing of the place. Where it names an address, one
button takes the outline to it, to the house or to the village; drag it the
rest of the way.

## Licence

Copyright © 2026 Ian Silantev. The source is here to be read, and the app to be
used for anything that is not business: your own plot, study, a hobby. Passing
it on, changing it, building on it or using it commercially needs the author's
permission. The terms are the [PolyForm Strict License 1.0.0](./LICENSE.md);
what others made is listed in [`THIRD-PARTY.md`](./THIRD-PARTY.md). For anything
beyond them, open an issue.

# The original web app

A desktop-first web app that turns a natural-language + structured brief about
a rural/homestead property into an editable, analyzed 2D site plan. See
[`PRD.md`](./PRD.md) for the full product spec this implementation follows.

## Running it

```bash
npm install
npm run dev      # dev server
npm run build    # typecheck + production build
npm run test     # vitest — placement/generation engine unit tests
```

Opens with a preloaded sample project ("Family Homestead — 21 Sotok") and
generates 3 layout variants automatically on first load.

## Architecture

- **`src/domain`** — the data model (`types.ts`), the object catalog
  (`objectLibrary.ts`), planning rules (`constraints.ts`), and category
  colors/labels (`categories.ts`). This is the single source of truth every
  other layer reads from.
- **`src/engine`** — pure, framework-free functions:
  - `textParser.ts` — bounded-vocabulary extraction from the free-text brief
    (deliberately not an LLM call — keeps generation deterministic and
    explainable; see PRD §9.5).
  - `sizing.ts` — turns structured inputs into a list of objects to place,
    sized by household need and planning mode.
  - `placement.ts` — the greedy, constraint-scored placement algorithm.
    Places structures/utilities as anchors, then works through animals and
    food zones largest-first within each priority tier so big fields don't
    get starved of space by smaller ones placed earlier.
  - `generate.ts` — orchestrates the above into 3 `LayoutVariant`s (Compact &
    Efficient / Production-Maximizing / Beauty-Balanced, or the user's chosen
    mode swapped in) plus the future-expansion reserve zone.
  - `analytics.ts` / `warnings.ts` — area accounting and constraint/overlap/
    capacity warnings, recomputed from `CONSTRAINTS` so scoring and warnings
    never drift apart. Also checks plot-boundary setbacks
    (`BOUNDARY_SETBACKS`) and a household-size-vs-plot-area guideline
    (`RECOMMENDED_M2_PER_PERSON`).
  - `pathsAndFences.ts` — synthesizes a gate point on the road-facing
    boundary edge, a paved driveway (gate → garage), a narrower entrance
    walk (gate → house), and gravel garden paths to other frequently-visited
    zones; fences wrap anything with `requiresFence: true`.
  - `exporters.ts` — SVG → PNG/PDF rasterization and JSON serialization.
  - `costs.ts` — rough cost estimate (land + per-object construction +
    annual upkeep) for a location, using `domain/costData.ts`'s region
    table (land price + labor/maintenance index per country/state) and
    static USD/EUR/RUB exchange rates.
- **`src/state/projectStore.ts`** — Zustand store. Each `LayoutVariant` owns
  its own undo/redo history stack (immutable snapshots), so switching
  variants never corrupts editing history.
- **`src/components`** — `canvas/PlanCanvas.tsx` is the interactive SVG
  editor (drag/resize/rotate/marquee-select, snap-to-grid, layers);
  `canvas/StaticPlanRender.tsx` is a non-interactive renderer shared by the
  comparison view and the export pipeline, so exports never visually drift
  from what's on screen.

## Key decisions

- **SVG over canvas/WebGL** for the plan — object counts are in the
  hundreds, not tens of thousands, so DOM-based hit-testing and per-object
  transforms are simpler and fast enough.
- **Rule-based placement, not an optimizer.** The engine is a greedy,
  constraint-scored heuristic — not true bin-packing or ML. It's fast,
  deterministic, and every placement decision traces back to an explicit
  rule, which is what makes the rationale panel possible. It will not always
  find the theoretically optimal layout on a very tightly packed plot.
- **Generator output is axis-aligned** (rotation 0° or 90° only), which
  keeps all the placement/overlap math exact AABB checks, even for
  non-rectangular object types (pool/gazebo ellipses, the L-shaped house) —
  those render as their true shape but are placed/collision-checked against
  their bounding box, the same simplification already used for circular
  wells and water tanks. Manual editing still supports free rotation.
- **Straight-line paths** (gate → house/garage, house → each
  frequently-visited zone) are an explicit MVP simplification, not real
  pathfinding around zone interiors — called out in the PRD as an accepted
  risk.
- **Building-code-style guidance (setbacks, fire/electrical clearances,
  household-area norm) is planning advice, not a compliance guarantee.**
  Distances (3 m house setback, 8 m house-to-outbuilding fire separation,
  250 m²/person, etc.) follow common dacha/allotment practice as a
  reasonable default, not any specific jurisdiction's actual code — flagged
  explicitly in the PRD's non-goals (no permit-grade compliance).
- **Location picker is a country/region dropdown, not an interactive map.**
  A literal clickable world map (e.g. Leaflet + GeoJSON boundaries) would
  need tile/boundary data this app doesn't otherwise depend on, for a UX
  win that a searchable dropdown mostly already delivers; a "Custom / other
  location" option with a manual USD/m² land price covers anywhere not in
  the built-in list. Cost figures (`domain/costData.ts`) are 2025
  market-report ballparks converted to a common USD baseline, not
  appraisals — real prices vary a lot by exact parcel.

## Extension points

- `OBJECT_LIBRARY` (domain/objectLibrary.ts) and `CONSTRAINTS`
  (domain/constraints.ts) are plain data — add a new structure/crop/animal or
  a new adjacency/separation rule without touching the placement algorithm.
- `MODE_WEIGHTS` and `buildProgram`'s per-category scaling
  (engine/placement.ts, engine/sizing.ts) are where a 5th planning mode would
  plug in.
- `textParser.ts`'s bounded vocabulary is the seam for swapping in an
  LLM-assisted extractor later (PRD §9.5, V2 roadmap) without touching
  placement.
- `StyleGuide`/`StylePreset` (domain/types.ts) is defined but only one preset
  ships — a second architectural palette would slot in via
  `CATEGORY_STYLES`.
