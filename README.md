# Navegao!!

A sat-nav for World of Warcraft Classic: the fastest way from where you stand to where you want to go, flight paths and
hearthstone included, through as many stops as you like, in the order you choose.

- **Routes with flights.** Navegao knows every flight master and every leg between them (from the client's own flight
  tables) and learns which ones your character has each time you open a flight master's map. It times each flight you
  take, so its estimates get better as you play.
- **Hearthstone.** When it is off cooldown and your home is on the way, the route uses it.
- **Several stops.** Add stops by Alt-clicking the world map, with `/navegao add <x> <y> [name]`, with the window's
  "Add where I stand", or from another addon. Move them up or down or take them out in the route window.
- **An arrow that follows the route**, not a straight line to the end: to the flight master, then from the landing on.
  With [TomTom](https://www.curseforge.com/wow/addons/tomtom) installed, TomTom's arrow is given each leg instead.
- **The route on the world map**: on foot in gold, flights in blue through every stop, the hearthstone in violet.

Works on its own, and inside [Completao!!](https://github.com/LechuckThePirate/Completao).

## Commands

| Command | |
|---|---|
| `/navegao` (`/ngo`) | show or hide the route window |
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
    NavegaoAPI.ShowPanel()
end
```

## Still to come

Boats, zeppelins and the tram (another continent is reached only with the hearthstone for now), roads and mountain
passes (walking is a straight line today), and a map of its own to pan and zoom, classic or built from the minimap.

## License

GPLv3.
