# Navegao!! — agent guide

World of Warcraft Classic addon: a sat-nav. Plans the fastest route from the player to one or more stops (walking, flight
paths, hearthstone; boats, zeppelins and roads to come), points the way with its own arrow or TomTom's, and draws the
route on the world map. Standalone, and used by Completao!! through `NavegaoAPI`. Only the Forever client (interface
16001) for now. Public repo `LechuckThePirate/Navegao` (branch `master`), GPLv3. Sibling addons with the same
conventions: `Completao`, `Embolsao`, `Aggreao` (under `D:\Source\WowAddons\`).

## How to work with the maintainer

- **Chat in Spanish from Spain** ("tú", never Argentine voseo). **Everything committed is in English**: code comments,
  test names, tool output, docs, commit messages. Only `Localization/<locale>.lua` holds other languages.
- Windows machine. Multi-line commit messages: write a file and use `git commit -F <file>`.
- Work in branches; after every change (tests green) commit and push. Merging to `master` and releases only when asked.

## Layout

- `Navegao.toc` lists the files in load order: `Localization/`, `Data/Forever/Taxi.lua`, `Modules/`, `Navegao.lua` (entry).
- `Modules/Core/` settings (`NavegaoDB` account: measured flight times; `NavegaoCharDB` character: known flight
  masters, hearthstone home, stops, options) and `Geo.lua` (points in world coordinates: `{ c, x = north, y = west }`).
- `Modules/Travel/` `Taxi.lua` (flight graph, known masters learnt on `TAXIMAP_OPENED`, the capitals (`TAXI_CAPITALS`)
  taken as known on a continent whose flight map is unseen (`ns.TaxiFlyable`), trips timed via `TakeTaxiNode`),
  `Transport.lua` (boats and zeppelins: docks, trips = half the loop's wait + the ride), `Hearth.lua`, `Planner.lua`
  (Dijkstra over start, goal, known masters, docks and home).
- `Modules/Core/Work.lua` long work in slices (a coroutine, 4 ms a frame; `ns.Work_Yield` inside the long loops):
  the periodic replan runs so, a plan over the terrain taking a tenth of a second or more.
- `Modules/Nav/Route.lua` the stops and the legs, replanned from the player's position on every change (at once) and
  every 10 s on foot (in slices). Terrain floods are cached (the goal's end of a replan does not move).
- `Modules/UI/` `Arrow.lua` (own arrow / TomTom bridge), `Panel.lua` (route window), `MapOverlay.lua` (world map lines,
  Alt-click). `Modules/API/API.lua` is the public `NavegaoAPI`: keep it stable, bump `version` on a breaking change.
- `Modules/UI/Screen.lua` Navegao's one window: the map on top, `Panel.lua`'s route section under it. Both continents
  share one plane, the "atlas" (`ATLAS` offsets: Kalimdor placed as on the game's world map, uiMap 947, whose art is
  drawn under everything as the sea; `ns.ToAtlas`,
  `ns.FromAtlas`); minimap tiles (`mapX_Y`: X grows east, Y south, 533.33 yards each) hang from a canvas placed once and only moved
  and scaled (cheap at any zoom); heading up turns each tile instead, so only near (tiles >= 24 px). Follow / explore.
  Zephras Isle is a continent of its own (2991, whose one map is a zone's, 2521: `ns.IsZoneMap`), which the world map
  leaves out: it goes in the empty sea between them.
- `Modules/UI/Search.lua` the search box at the top of the window: quests in the log (the game map's spot for each,
  `C_QuestLog.GetQuestsOnMap`), flight masters, home, docks, the layers' dungeons/POIs, subzones and zones; names
  folded (`ns.Search_Fold`), still things gathered once, the rest every 3 s. Enter go, Shift stop, Ctrl look.
- `Modules/UI/QuestieBridge.lua` quest objectives still to do, for the "questie" layer and the search. From QuestieDB's
  public API (`LibQuestieDB`, contract 4) when installed: quest log (`GetQuestLogTitle`) + `C_QuestLog.GetQuestObjectives`
  matched by index to QuestieDB's objectives in Questie's order (creatures, objects, items, kill credits, spells, event;
  `ObjectiveFirst` hints); spawns per AreaID (already Forever's coordinates, 0-100) through
  `Support.Get("ZoneDB").private.areaIdToUiMapId` (Lua source strings, decoded once). Else Questie's own map icons
  (`QuestieLoader:ImportModule("QuestieMap").questIdFrames`). Nothing copied: QuestieDB's licence is unclear.
  The quests one can take ("givers" layer, `ns.Questie_Givers`) only from Questie's frames whose `data.Type` is
  `"available"`: Questie has already filtered them by level, faction, class and chains.
- `Modules/UI/CompletaoBridge.lua` a click on a quest's pin (`pin.questID`: the log's quests, the objectives) opens it
  in Completao through its public `CompletaoAPI` (`HasQuest`, `ShowQuest`); a press that drags the map opens nothing.
- Alt-click on Questie's world map icons (`ns.Questie_Mouse`, QuestieBridge): `GLOBAL_MOUSE_DOWN/UP` + `GetMouseFoci`,
  the icon only read. Never hook or move Questie's frames (pooled; its makers asked addons to leave them alone).
- `Modules/UI/OpenMapBridge.lua` OpenMap (optional seamless world map) through its public `OpenMapAPI` (major 1, its
  repository's docs/api.md): under its stitched view the route is placed by world position (`CanvasFromWorldPos`, above
  `ArtTopLevel`), Alt-click asks `CursorPosition`/`MapAt`, and a menu/tray switch (`RegisterMenuToggle`) shows or
  hides the route (option `mapRoute`), right-click the window. Nothing copied from it.
- `Modules/UI/Shots.lua` `/navegao shots`: the CurseForge page's screenshots, taken by itself scene by scene (the
  player's own route), each scene's part of the screen noted in `NavegaoDB.shots`; after a `/reload`,
  `node tools/shots.mjs` crops them into `images/screencaps/` (ffmpeg).
- `Modules/UI/Widgets.lua` `ns.IconButton`: every button is an icon with a tooltip (`SetIcon`, `SetTip`), no text buttons.
- `Modules/UI/MinimapButton.lua` the minimap button (`NavegaoCharDB.minimap`: angle, hide), `Icons/Navegao.png` the
  icon (256 x 256, round, cut from the art in `images/ai/` with ffmpeg; also the TOC's `IconTexture`).
- `Modules/UI/Layers.lua` what the game's world map shows (quests, flight masters, POIs, dungeon entrances, group, map
  pin, corpse), each a layer with an `available()` check; the "Show" drop-down. Pins are cached 3 s per continent.
- `Data/Forever/Minimap.lua` is **generated** by `node tools/wago_minimap.mjs` (about four minutes, one page every
  1.5 s) from the public file list at wago.tools: `[continent][X * 100 + Y] = FileDataID`. Never hand-edit.
  Then `--prune <game folder>` drops the tiles the installed client lacks (it paints them bright green), and last
  `--isles <game folder>` adds the continents the file list may not name (Zephras Isle), from that client.
- `Data/Forever/Land<continent>.png` are **generated** by `node tools/sea_mask.mjs` from the installed client's tiles
  (`tools/casc.mjs` reads its storage, `tools/blp.mjs` its textures; ffmpeg): masks over the minimap tiles that cut the
  open sea off them. Redo them after `Minimap.lua`.
- `Modules/Travel/Terrain.lua` the ground as a grid of the terrain's chunks (33.3 yards): `Data/Forever/Steep.lua`
  (too steep to cross, rough, and each rough chunk's ways out, `ns.EXITS`, from its 8 x 8 cells' slopes: a narrow
  ramp between cliffs stays open, a cliff band is shut) and `RoadGrid.lua` (roads), one bit a chunk, base64 rows. The planner floods it (binary heap)
  2500 yards round the start and the goal: walks there go round mountains and the sea and, with "Follow roads", along
  roads, carrying `leg.path`; no way over the ground → planned again over straight lines.
- `Data/Forever/Steep.lua` and `RoadGrid.lua` are **generated** by `node tools/terrain_slopes.mjs fetch|build` and
  `node tools/terrain_roads.mjs fetch|build [--picture]` from the client's terrain (root and `_tex0` ADT files at
  wago.tools, one a second, about an hour each; only a small mask per tile is kept, in `tools/local/terrain/`, so a
  rebuild needs no new download). Road textures are matched by name (`ROAD_TEXTURES`, picked by eye with
  `tools/local/trail_census.mjs`); textures that are also a zone's ground (`PAINTED_ROADS`: the Hinterlands', Arathi's)
  count only where painted over another ground and as thin lines (`<continent>_layers/` keeps the ground apart).
- `Data/Forever/Taxi.lua` is **generated** by `node tools/wago_taxi.mjs [--build X]` from the client's TaxiNodes,
  TaxiPath and TaxiPathNode tables at wago.tools (product `wowf`), boats and zeppelins included (the paths between no
  two flight masters that stop at two docks or more; `TRANSPORT_KINDS` names the zeppelins and the Alliance's boats).
  Never hand-edit.

## Commands (repo root)

```powershell
lua test/busted.lua                       # all tests, no busted install needed
luacheck Navegao.lua Localization Modules Data/Data.test.lua Navegao.test.lua test setupTests.lua
node tools/wago_taxi.mjs                  # regenerate Data/Forever/Taxi.lua
```

Deploy for testing: copy the addon files (no tests, tools) into
`D:\Games\World of Warcraft\_forever_\Interface\AddOns\Navegao`, then `/reload`.

## Infra and release

- **CI:** `.github/workflows/ci.yml` (luacheck + busted on every push). Actions are pinned by commit SHA; Dependabot
  (`.github/dependabot.yml`) updates them weekly.
- **CurseForge:** project "Navegao!!: Forever", id **1878043** (`## X-Curse-Project-ID` in `Navegao.toc`),
  https://www.curseforge.com/wow/addons/navegao-forever. Its page text is `CURSEFORGE_DESCRIPTION.md` (pasted by hand in
  the project's Description tab, Markdown), kept out of the package by `.pkgmeta` with tests, tools and images.
- **Screenshots:** `/navegao shots` in game, `/reload`, then `node tools/shots.mjs` puts them in
  `images/screencaps/*.png`. On a push to master touching that path (or `gh workflow run sync-media.yml`),
  `.github/workflows/sync-media.yml` optimizes and rsyncs them to
  `https://media.joanvilarino.online/navegao/images/screencaps/`, which `CURSEFORGE_DESCRIPTION.md` references. Secret
  `NAVEGAO_MEDIA_SSH_KEY`: the key of `navegao-deploy` on the maintainer's VPS, a user that can only rrsync into
  `/srv/embolsao-media/navegao` (as Completao's `completao-deploy`). Never add a write deploy key to this repo.
- **Release** (only when asked): `CF_API_KEY` belongs to the `release` environment, which only `master` and `v*` tags can
  use. On `master`, one commit `chore: release X.Y.Z` (`X.Y.Z-beta` for a beta) that bumps `## Version` in `Navegao.toc`
  (never with the suffix) and renames `## Unreleased` to the version in `CHANGELOG.md`. Then `git tag vX.Y.Z`, push
  `master` and the tag, and run `gh workflow run release.yml --repo LechuckThePirate/Navegao --ref vX.Y.Z`
  (workflow_dispatch; BigWigsMods/packager uploads to CurseForge and creates the GitHub release). Watch with
  `gh run watch`. A tag containing `alpha`/`beta` goes out as a GitHub pre-release and a CurseForge Beta file, any
  other as "Latest" and a CurseForge Release file.

## Code conventions

- Lua 5.1. `local _, ns = ...` in every file; no new globals beyond `.luacheckrc`'s.
- English text is the localization key: `ns.L["Some text"]`; `Localization/Locale.test.lua` checks every locale covers
  exactly the keys the code uses.
- Every module has a `*.test.lua` next to it starting with `dofile("setupTests.lua")`; `test/Addon.lua` has a small test
  world (`NewNavegao`, `At`, `StandAt`, `OpenFlightMap`, `Elapse`). Tests set globals through `_G.X`.
- Comments explain why, short. User-visible changes go in `CHANGELOG.md` under `## Unreleased`.

## Facts learnt from the Forever client (probe, 2026-12-01)

- Minimap tiles load by FileDataID only (`world/minimaps/<continent>/mapX_Y.blp`), never by path.
- `C_TaxiMap.GetTaxiNodesForMap` lists every master of a continent (both factions) without telling which are known;
  `C_TaxiMap.GetAllTaxiNodes` at an open flight map gives `state` 0 current / 1 reachable / 2 unreachable.
- `UnitPosition` returns world x (north), y (west), z, continent; the flight tables use the same coordinates.
- `GetBindLocation` gives only the home's name: its place is learnt in game (the innkeeper's
  `ERR_DEATHBIND_SUCCESS_S` message, where the hearthstone lands); until then, the flight master of that town.
- No `GetQuestLogTitle`: the quest log is read with `C_QuestLog.GetNumQuestLogEntries` / `GetInfo` / `IsComplete`
  (only read: writing to `C_QuestLog` taints the game's UI).
- `SetPropagateMouseClicks` is protected in combat, on the addon's own frames too: a pin hands its clicks to the map.
