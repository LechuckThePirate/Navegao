# Navegao!!

**A sat-nav for Azeroth.** Tell Navegao!! where you want to go and it works out
the fastest way there from where you stand: on foot, by flight path, by boat or
zeppelin, with your hearthstone when it helps, through as many stops as you
like, in the order you choose. Then an arrow walks you there, leg by leg.

![Navegao!!: the map and the route, in one window](https://media.joanvilarino.online/navegao/images/screencaps/main_window.png)

---

## Features

### Routes with flights
Navegao!! knows every flight master and every leg between them, straight from
the client's own flight tables, and learns which ones your character has each
time you open a flight master's map. It times each flight you take, so its
estimates get better as you play. On a continent whose flight map you haven't
opened yet, it takes your faction's capitals as known.

![The whole route at once: on foot in gold, the flight in blue](https://media.joanvilarino.online/navegao/images/screencaps/whole_route.png)

### Boats and zeppelins
Every boat and zeppelin of the client, between the old ports and the new ones:
the route takes them to cross to the other continent or along a coast, the wait
at the dock included.

### Hearthstone
When it is off cooldown and your home is on the way, the route uses it.

### On foot, over the real ground
Near where you start and where you go, walks go round mountains, cliffs and the
open sea and, with **Follow roads** on, along the roads -- both read from the
game's own terrain, so they are there for the whole world from the start.

### Several stops
Add stops by **Alt-clicking** Navegao's map or the world map, with
`/navegao add <x> <y> [name]`, from the search box, or from another addon. Move
them up or down or take them out under the map.

### An arrow that follows the route
Not a straight line to the end: to the flight master, then from the landing on.
With [TomTom](https://www.curseforge.com/wow/addons/tomtom) installed, TomTom's
arrow is given each leg instead.

![Navegao's own arrow, pointing along the route](https://media.joanvilarino.online/navegao/images/screencaps/arrow.png)

### One window
`/navegao` opens the sat-nav's own map on top and the route under it: what to do
now, the time left, the legs and the stops. The map is the whole world, both
continents side by side, drawn from the game's minimap tiles, near or far. It
follows you, north up or turning with you; drag it to look around, zoom as far
in or out as you like, and a button fits the whole route in view.

![Far out: a whole continent at a glance](https://media.joanvilarino.online/navegao/images/screencaps/world_far.png)

### Search
The box at the top of the window finds quests in your log, flight masters, your
home, docks, dungeons, points of interest, subzones and zones. **Enter** goes
there, **Shift** adds it as a stop, **Ctrl** just looks.

![Searching places, flight masters and quests](https://media.joanvilarino.online/navegao/images/screencaps/search.png)

### What the game's map shows, on yours
Quests in your log, flight masters (known and not), points of interest, dungeon
entrances, your group, the map pin and your corpse -- pick them in the **Show**
drop-down. With [Questie](https://www.curseforge.com/wow/addons/questie) or
QuestieDB installed, the objectives still to do of the quests in your log too.

![What the game's map shows, on Navegao's](https://media.joanvilarino.online/navegao/images/screencaps/show_menu.png)

### Route on the world map
On foot in gold, flights in blue through every stop, the hearthstone in violet.

![The route on the world map](https://media.joanvilarino.online/navegao/images/screencaps/world_map.png)

### Works with OpenMap
With **OpenMap**'s seamless world map, the whole route is drawn across
every zone at any zoom, Alt-click adds a stop wherever you click (Questie's icons too), and Navegao!! has a button in OpenMap's menu: a
click shows or hides the route, a right-click opens Navegao!!'s window.

![The whole route on OpenMap's seamless map](https://media.joanvilarino.online/navegao/images/screencaps/openmap.png)

### Options
Follow roads, avoid mountains and cliffs, smart zoom (the map frames the leg under way) and TomTom's arrow
instead of Navegao's, in the gear's drop-down. A minimap button opens the window (right click: the options).

![The options](https://media.joanvilarino.online/navegao/images/screencaps/options.png)

---

## Better with Completao!!

Navegao!! works on its own, and inside
[**Completao!!**](https://www.curseforge.com/wow/addons/completao-forever), the
quest chain browser: with both installed, Completao's **Waypoint** becomes
**Navigate** and plans a route to the quest (with **Add to route** in its
right-click menu), and a click on a quest's pin on Navegao's map opens that quest in
Completao, in its chain, with its details.

> **More from the same author** for WoW Forever:
> - [**Completao!!**](https://www.curseforge.com/wow/addons/completao-forever) -- every quest, in order: quest chain trees with requirements, steps and rewards.
> - [**Embolsao!!**](https://www.curseforge.com/wow/addons/embolsao) -- one bag to rule them all: your bags and your bank in a single, clean window.
> - [**Aggreao!!**](https://www.curseforge.com/wow/addons/aggreao) -- know who has the aggro before the mob does.
> - [**Fabrikao!!**](https://www.curseforge.com/projects/1733457) -- your professions companion: every recipe, where to learn it, and the way to get there.

---

## Commands

| Command | |
|---|---|
| `/navegao` (`/ngo`) | show or hide the window (map and route) |
| `/navegao add <x> <y> [name]` | add a stop on the map you are on |
| `/navegao clear` | clear the route |
| `/navegao arrow own\|tomtom` | which arrow to use |

## For other addons

```lua
if NavegaoAPI then
    NavegaoAPI.NavigateTo(uiMapID, x, y, "Title")  -- the route becomes that spot
    NavegaoAPI.AddStop(uiMapID, x, y, "Title")     -- one more stop at the end
    NavegaoAPI.Clear()
end
```

## Still to come

The Deeprun Tram, the roads of the zones whose roads are plain dirt, and timing
the boats as the flights are timed.

## Supported game versions

- Classic "Forever"

## License and credits

Navegao!! is free software under the **GNU General Public License v3**.
Copyright (C) 2026 LechuckThePirate.

Flight paths, boats, zeppelins, minimap tiles and terrain are read from the
game client's own data. World of Warcraft is a trademark of Blizzard
Entertainment, Inc.; Navegao!! is not affiliated with or endorsed by Blizzard,
Questie or TomTom.

## Localization

Interface in English and Spanish (`esES` / `esMX`); other clients get English.
Missing a translation for your locale? Open an issue or a PR on GitHub.

## Feedback & Issues

Found a bug or a wrong route, or have an idea?
[Open an issue on GitHub](https://github.com/LechuckThePirate/Navegao/issues).
