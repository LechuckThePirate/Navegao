# Changelog

## Unreleased

- New: Zephras Isle. Navegao!!'s map shows it (in the sea between the continents), with the player, the route, the stops
  and its pins; the search finds the isle, its places and its quests; on foot the way goes round its cliffs and keeps
  off the void, and along its roads with "Follow roads". Before, routes there were straight lines nobody could see.
- New: the sea on Navegao!!'s map is the game's own drawn world map, instead of the minimap's almost black water. The
  far north of the Eastern Kingdoms, cut off when zoomed out, shows too.
- Fixed: bright green squares off some coasts (minimap tiles this client doesn't have).
- Fixed: the hearthstone could be routed to the wrong place (home in Orgrimmar, drawn and timed as if it led to
  Grom'gol): any system message could set where home is. Only the innkeeper or the hearthstone itself does now. Homes
  saved by older versions are forgotten; until the place is learnt again, the flight master of home's town stands in.
- New: Alt-click on one of Questie's icons on the world map (OpenMap's too) adds a stop right there, named after the
  quest, creature or object. Before, the icon kept the click and nothing happened.

## 0.3.1

- Fixed: "AddOn 'Navegao' tried to call the protected function 'Frame:SetPropagateMouseClicks()'" when a new pin came
  up on Navegao!!'s map during combat.
- Fixed: zoomed in on the world map (OpenMap's above all), the route's lines and the stops' marks grew with the map
  until they covered it. They now keep the same size on the screen at any zoom, and the marks sit right on their stop.

## 0.3.0

- New: with Questie, the quests you can take (its "!") show on Navegao!!'s map, a layer of their own in "Show"
  ("Quests to take (Questie)"), and the search finds them by the quest's name or the giver's. Navegao!! shows the
  ones Questie shows: your level, faction, class and the chains you have done are already taken into account.

## 0.2.0

- Fixed: zoomed out, the legs after the one under way could hardly be seen (faint and dashed both); they are now
  less faint, the dashes telling them apart.
- New: works with OpenMap. On its seamless map the route and the stops are drawn whole at any zoom (not just on
  the zone in the middle), Alt-click adds a stop wherever you click, and Navegao!! has a button in OpenMap's menu and
  tray: a click shows or hides the route on the map, a right-click opens Navegao!!'s window.
- New: "Route on the world map" in the options, to hide the route from the game's world map.
- Fixed: in the game's AddOns list Navegao!! sat in no category; it is now under Map, as OpenMap is.
- New: distance units in the options menu (Automatic, Meters, Yards; a click changes them). Automatic now goes by the
  realm's region, as Completao!! does: meters and km everywhere except on US realms, where it is yards.
- Fixed: in the air, the yards shown (in the window and on the arrow) were to the flight master you took off from.
  They are now to where the flight lands, along the way it flies.
- New: while the route is planned again in the background, a turning arrow and "Planning the route..." show at the
  bottom left of the map (only when it takes more than a quarter of a second).
- Fixed: off a zeppelin or a boat before its end (jumped off), the route stayed on "Take the zeppelin..." for
  minutes. Ten seconds without moving like a ride and Navegao takes you off it and plans from where you are; the X
  on the ride's leg ("Not on it any more") does it at once.
- Fixed: back home by the hearthstone (or off a boat or a zeppelin), the route stayed on that leg and never went
  on: the plan from there was started again every half second, and since it now runs in the background it never
  got to the end. It is started once.
- Fixed: after using the hearthstone, the route could still say "Use your hearthstone" once home: the plan made
  right after the loading screen, when the game tells no cooldown yet, used it again. A hearthstone just used, or
  one that would take you where you already are, is no longer part of the route.
- Fixed: taking a flight (and landing, opening a flight map, changing the stops) froze the game for about a second
  while the route was planned again. Every replan now runs in the background; the route on screen stays till then.
- Changed: a route of many stops handed over by another addon (Completao!!'s quest route) no longer freezes the
  game for seconds: it is planned once, in the background, instead of once a stop ("Planning the route..." until then).
  New in the API: `NavegaoAPI.NavigateThrough(stops)`.
- Fixed: after landing (Rog'mar), the route could stay on "Go to Rog'mar" at 0 yards and never go on: two walks
  in a row through the flight master where you stood. Two walks in a row are now one.
- Fixed: reaching a stop froze the game for up to a second while the rest was planned again. The legs to the next
  stop stand at once and are planned again in the background.
- Fixed: in the air the route was sometimes planned again from where you were flying, and asked you to walk to the
  flight master below ("Go to the flight master: Camp Taurajo"). In the air the flight you took is now always the
  first leg, and the rest is planned from where it lands; nothing is planned from up there.
- Fixed: with smart zoom on, a long leg running north or south (a flight, in the air) left your arrow out of the map:
  the frame was measured along the map's width, and the window is wider than tall. It now fits the shorter side.
- Changed: on Navegao's map and on the world map, only the leg under way is drawn bright and solid; the rest of the
  route is faint and dashed, so it is clear which way to go now. After a click on a leg to look at it, that leg
  is the bright one.
- New: a click on a leg under the map ("On foot  Go to...", "Flight  Fly to...") zooms the map to just that leg; the
  crosshair goes back to following you.
- Changed: every leg of the route is listed under the map (no more "... and 19 more"): six at a time, the mouse
  wheel over them scrolls the rest.
- Changed: the list of stops under the route shows three at a time; the mouse wheel over it scrolls the rest, and a
  stop you move up or down stays in sight.
- New: a thin scroll bar beside both lists when they have more than they show; a click on it jumps there.

## 0.1.0-beta

- New: with Completao!! installed, a click on a quest's pin on Navegao's map (a quest in your log, or one of its
  objectives) opens that quest in Completao, in its chain with its details. The pin's tooltip says when it can.
- Fixed: "Heading up" left the map north up on long legs: the smart zoom went out past where the map can turn. Heading
  up it now stays near enough (and the map turns out to 4000 yards across instead of 2500). When the map can't turn
  (exploring, or zoomed far out) the button goes yellow and its tooltip says why.
- New: quest objectives on Navegao's map ("Show" > "Quest objectives (Questie)": the swords to slay, the bags to
  loot...) and in the search, by the target's name or the quest's, each target once at its spot nearest you. With
  QuestieDB installed (Questie itself not needed) Navegao works them out from your quest log, only the objectives
  still to do; without it, but with Questie running, it reads Questie's own icons. Nothing of their data is copied.
- New: a map button under the route shows the whole route at once (you, every leg and every stop, fitted in the
  map); the crosshair goes back to following you.
- Changed: every button of the window is an icon with a tooltip (show, options, zoom, smart zoom, north up / heading
  up, center: a crosshair always under the zoom, greyed out while the map follows you, the stops' up / down /
  remove, clear route); "Add where I stand" is gone, and "Clear route" only shows
  when there is a route.
- New: on a continent whose flight map your character hasn't opened yet, the route takes your faction's capitals'
  flight masters (Stormwind, Ironforge, Rut'theran; Orgrimmar, Thunder Bluff, Undercity) as known instead of
  sending you everywhere on foot. Once you open a flight map there, only what it says counts.
- Fix: aboard a boat or zeppelin the route no longer sends you back to the dock or on foot from the deck: it learns
  you boarded (leaving the dock faster than any mount, out over the sea, or arriving on the other continent after the
  loading screen) and keeps the ride until it docks.
- New: a search box at the top of the window: type a few letters and go. It finds the quests in your log (at the
  spot of the objective under way, or the turn-in), the flight masters, your hearthstone's home, the docks of the
  boats and zeppelins, dungeon entrances, the map's points of interest, the towns and places of every zone, and the
  zones; accents and capitals don't matter. Enter (or a click) goes there, Shift adds it as one more stop, Ctrl (or
  right-click) shows it on the map. With the box empty it lists your quests, the nearest first. `/navegao search
  <text>` opens it.
- New: routes from where you stand to one or more stops, on foot (never across the open sea), by flight path and with
  the hearthstone, the fastest way the character can take.
- New: every flight master and leg of the Forever client, from its own flight tables; the ones your character knows
  are learnt each time you open a flight master's map, and each flight you take is timed for better estimates.
- New: an arrow that follows the route, or TomTom's arrow fed with each leg when TomTom is installed.
- New: the route drawn on the world map; Alt-click the map to add a stop.
- New: boats and zeppelins (the old ports' and Forever's new ones), from the client's own tables; the route takes
  them to change continent or go along a coast, the average wait at the dock included; the other faction's too
  when nothing else gets there (a rogue slips aboard far more easily).
- New: on foot near the start and the goal, walks go round mountains, cliffs and the open sea and, with "Follow
  roads" (Options), along the roads and Kalimdor's trails, from the game's own terrain; the arrow and the map follow
  the way. The route is checked again every few seconds without stalling the game.
- New: flights drawn the way they really fly; the Options drop-down (follow roads, avoid mountains, smart zoom,
  TomTom's arrow).
- New: Navegao's icon, and a minimap button: click to show or hide the window, right-click for the options, drag
  to move it; `/navegao minimap` hides or shows it.
- New: `NavegaoAPI` for other addons.
- New: Navegao's window (`/navegao`): its own map on top and the route under it (what to do now, the time left, the
  legs, the stops to reorder or remove). The map shows both continents side by side, from the minimap tiles at any
  zoom; follows you north up or heading up, drag to explore, zoom with no
  limit, Alt-click to add a stop.
- New: the "Show" drop-down puts on Navegao's map what the game's map shows: quests in your log, flight masters,
  points of interest, dungeon entrances, your group, the map pin and your corpse; zoomed far out (more than 8000
  yards across) only the flight masters stay.
