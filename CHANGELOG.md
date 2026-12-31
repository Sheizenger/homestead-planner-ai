# Changelog

Made from `Homestead/Homestead/Changelog.json` by `scripts/release.py`; the app
shows the same under Help. Versions follow [semver](https://semver.org).

## 1.6.0 — 2026-12-31

Figures of the place itself.

### Added

- Living off the grid: turn mains electricity off, or write “off-grid”, and the plan gets the panels, the battery and a generator for it, with the fuel in the bills.
- What the land gives back in a year: food at shop prices, power and water of your own, less seed, feed and upkeep; and in how many years the panels pay for themselves.
- Heating by how warm the house is built, with hot water and cooling in summer, and a list of where the electricity goes.
- A year’s supply by kinds of food against what people eat, and what will be left over to sell or give away.
- Shade: a bed or panels behind something tall are pointed out, and counted to give less.

### Changed

- Plans are laid out the way people live: greens by the kitchen, beds together as one garden, compost beside them, firewood by the stove, the drain short, and the well 15 m from the animals and above what soaks in.
- Harvest, watering and rain in the tank are counted by the months of that very place, and only what people can eat counts as food for the year.
- Solar panels are priced by the kilowatt at the prices of 2026, and give less on a roof turned away from the sun.
- Tight plans are made several times faster, and plots up to 120 ares are gone over a second time.

### Fixed

- The power balance left out hot water and electric heating, so a house looked more self-sufficient than it is.
- Houses in mild winters were counted as needing no heating at all.
- What already stands on the plot is kept up every year like the rest, and that was not counted.

## 1.5.0 — 2026-12-31

Say it in your own words.

### Added

- The description is read whole: how big the plot is and what shape, the town, the river, who will live there, how large the house, the sauna and the beds should be, what not to build. What was understood is shown beside it as you type.
- A plot without a house: with its gate, its paths and everything else.
- Pull a thing by its corner to make it larger, move it with the arrow keys, and measure any distance with a tape.
- Seasons: snow and lit windows, blossom, harvest, autumn leaves. Choose the month at the foot of the plan.
- A hay meadow and a woodlot for large plots, with the hay taken off the feed bill and the wood off the heating.
- Power month by month: what the panels give in December, and how much of what you use is really your own.
- Earlier versions of every plan, and a month to put back a deleted one.
- Share a plan as a 3D page that opens in any browser, a spreadsheet of its figures, or a calendar of the year’s work.
- 26 more Russian towns, 128 places in all.

### Changed

- What nobody asked for, a shed, a terrace, compost, can be turned off, and gives up its place first when the plot is tight.
- Solar panels are counted by the sun that falls on a tilted panel, from NASA’s figures for the place. The figures before were 5 to 20% too high.
- Plans are made in about a third of the time, and small plots find room for more.

### Fixed

- Asked for no house, the planner built one, or left the land without a gate and paths.
- “Kursk” brought hens and “fourteen” was not a number: words and names are told apart now, and numbers are read in words too.

## 1.4.0 — 2026-12-31

From the paper to its place on the map.

### Added

- An extract from the Russian land register shows the plot’s address, and one button takes the plot there on the map: to the house where the map knows it, or to the village or the district.

### Fixed

- Starting the outline over took away the drawing and left the note about the paper’s grid.

## 1.3.1 — 2026-12-30

Files from the Russian land register, checked against real ones.

### Added

- The ZIP an extract arrives in opens as it is, and so does a KMZ.
- The plan of a whole cadastral block: find your plot in it by its number.

### Fixed

- Boundaries of blocks, zones and districts in a file from the register were offered as plots, and so were holes in a plot. Some extracts were not read at all, or showed a number the plot had before.

## 1.3.0 — 2026-12-29

Your plot as it is on paper.

### Added

- The boundary of the plot out of a file: an extract from the Russian land register, GeoJSON, KML, GPX, GML, or rows of coordinates copied from a paper. Drop the file on the window where the plot is chosen.
- The boundary straight from the land register in France, Spain, the Netherlands, Czechia, Switzerland, Norway, Estonia, Slovenia and ten of the United States.
- Drag things out of the list onto the plan, right to where they should stand.
- The whole outline of a plot moves by a handle in the middle of it.

### Changed

- Small plots are gone over once more after everything has been placed: what breaks a rule finds a better spot and the beds make way for it. On six ares every distance to the neighbours and the road is kept now.
- A new plan starts with the winters and the building rules of the town your Mac's clock points to. You can choose another on the start screen.
- The app is now under a licence of its own: free for your own plot and for study, business by agreement.

### Fixed

- A septic tank in Russia was put at half as much again as it costs, and a sauna at two thirds. Both now go by what is asked for them in 2026, and so does firewood in Russia, Germany, France and Poland.
- Starting the outline of a plot over, or taking a corner off it, could close the app.
- “Move closer” moved things without bringing them any closer.
- A file dropped on the 3D view took the place of the plan.

## 1.2.0 — 2026-12-29

Build it stage by stage, at your own prices.

### Added

- Stages: what to build first, what each stage costs and what the place looks like when it is done. Put in what you have and what you can set aside, and see in what year each will be paid for.
- Your own prices for anything on the plan, and for the land.
- Rabbits, pigs and cows, with their sheds, feed, water, work and what they give.
- Tell the plan what to do: “move the sauna to the river, no pool, add three beehives, a barn instead of the shed”. What is not clear is left alone.
- Plans side by side, drawn and in figures, with the best of each marked. One button makes a plan for every aim.
- Your plans are kept in the app and open from the start screen.
- How the harvest grows from the first summer, while the trees do.

### Changed

- What you take off a plan stays off the next one, and what you add comes with it.
- Starting a new plan loses nothing, so the app no longer asks.

### Fixed

- On a narrow plot the garage ended up behind the house with no way in. Now a car always gets to it straight from the road.
- When there is not enough room, distances the building rules ask for are the last thing to give way.
- Something named in the description came back into the plan after it was unticked.
- A patio could land far from the house, and a dock on top of a building by the water.
- Roof panels stayed in the air when the house was deleted.
- Russian rules read again from the text of SP 53.13330: it asks for no 12 m between the house and animals, but does ask for 5 m between outbuildings and the road, and for no more than 30% of the plot to be built over.
- Animals in the United States: 25 ft from the property line, not 5.
- Building near Moscow was put more than a quarter too low.
- The app says so when a plan cannot be kept, and asks before putting it away. What was done in the last second before quitting is kept too.
- Opening or starting another plan while one was being made put the new layout into the wrong plan.
- “15,000” typed as a price or an area was read as fifteen.
- ⌘⌫ and ⌘Z in a text field acted on the plan and not on the text.
- The report lists every issue, not the first eight.
- Russian rules also watch how much of the plot is built over and paved together, and how far the house stands from the street.
- Without the internet, looking for a plot says so, and not that there is no such place.
- On a small screen the start page had no room.
- On a small plot things stand exactly at the distance asked for, so more of the rules are kept.
- The site plan in the report fills the page, and its figures no longer lie on the buildings.

## 1.1.0 — 2026-12-29

Small plots, what already stands, and a drawing to scale.

### Added

- What already stands on the plot stays on every plan and out of the cost. Buildings the map knows are put there for you.
- Locked things keep their place when you make another plan.
- A site plan to a round scale in the report, with every side measured, and the same as DXF for an architect.
- Heating: how much heat the house needs where you are, and what it costs with gas, firewood, a heat pump or electricity.
- The year: what to sow, plant, pick and check, and when, by the climate of the place.
- What would help: changes worked out on your own plan, with what each would give.
- Two-storey houses.
- A history of changes: go back several steps at once.
- Building rules for the United States.

### Changed

- Beds grow into the ground that is left free, and the app says when there was no room for all you asked.
- Works on macOS 15 and later.

### Fixed

- Plots of 400 to 1,000 m² lost their garden.
- Russian rules asked for 15 m between the house and an outbuilding on the same plot. No such distance is required.
- Paths ran along the fence or through it.
- The shade of the house was reckoned on the wrong side. The plan now knows where south is on your plot.
- Something could be put in front of the garage door when space was short.

## 1.0.0 — 2026-12-26

A plan of your land in 3D.

### Added

- Plans from a description, in a 3D view you can turn, with everything on it movable.
- A real plot from a listing, a link or coordinates, with its hills, roads, climate and soil.
- Plots of any shape, drawn on the map or on squared paper.
- Pipes and cables under the ground, below the frost of that very place.
- Harvest, power, water, work, bills and the cost of building.
- Fences and hedges of eight kinds, gates, and a front gate of its own for the house.
