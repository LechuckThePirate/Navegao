# Navegao!!

A sat-nav for World of Warcraft Classic: the fastest way from where you stand to where you want to go, flight paths and
hearthstone included, through as many stops as you like, in the order you choose.

- **Routes with flights.** Navegao knows every flight master and every leg between them (from the client's own flight
  tables) and learns which ones your character has each time you open a flight master's map. It times each flight you
  take, so its estimates get better as you play.
- **Boats and zeppelins.** Every boat and zeppelin of the client, between the old ports and the new ones, from its own
  tables: the route takes them to cross to the other continent or along a coast, waiting at the dock included.
- **Hearthstone.** When it is off cooldown and your home is on the way, the route uses it.
- **On foot, the ground.** Near where you start and where you go, walks go round mountains, cliffs and the open sea,
  and, with "Follow roads" on, along the roads: both from the game's own terrain (its heights and the road textures
  painted on it), so they are there for the whole world from the start.
- **Several stops.** Add stops by Alt-clicking Navegao's map or the world map, with `/navegao add <x> <y> [name]`, with
  "Add where I stand", or from another addon. Alt-clicking Questie's icons on the world map works too. Move them up or down or take them out under the map.
- **An arrow that follows the route**, not a straight line to the end: to the flight master, then from the landing on.
  With [TomTom](https://www.curseforge.com/wow/addons/tomtom) installed, TomTom's arrow is given each leg instead.
- **The route on the world map**: on foot in gold, flights in blue through every stop, the hearthstone in violet.
- **One window** (`/navegao`): the sat-nav's own map on top, the route under it (what to do now, the time left, the
  legs, the stops to reorder). The map is the whole world, both continents side by side, drawn from the game's minimap
  tiles, near or far. It follows you, north up or turning with you; drag it
  to look around, zoom as far in or out as you like, Alt-click to add a stop.
- **What the game's map shows, on yours**: quests in your log, flight masters (known and not), points of interest,
  dungeon entrances, your group, the map pin, your corpse; pick them in the "Show" drop-down.

Works on its own, and inside [Completao!!](https://github.com/LechuckThePirate/Completao).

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
    NavegaoAPI.NavigateTo(uiMapID, x, y, "Title")  -- x, y from 0 to 1 (or 0 to 100); the route becomes that spot
    NavegaoAPI.AddStop(uiMapID, x, y, "Title")     -- one more stop at the end
    NavegaoAPI.Clear()
    NavegaoAPI.GetStops()                          -- { { title = ... }, ... }
    NavegaoAPI.IsNavigating()
    NavegaoAPI.ShowPanel()                         -- opens the window (ShowScreen does the same)
end
```

## Still to come

The Deeprun Tram, the roads of the zones whose roads are plain dirt, and timing the boats as the flights are timed.

## License

GPLv3.
