**Subreddit:** r/wowaddons
**Flair:** Addon Release / Update
**Post type:** image gallery — 1) `navegao_header.jpg`, 2) `route_panel.png`, 3) `../screencaps/openmap.png`,
4) `../screencaps/world_map.png` — with the text below as the body
(if the gallery doesn't allow a body, post the text as the first comment).

---

**Title:**

> [Classic / Forever] I made Navegao!!, a sat-nav for Azeroth: the fastest route from A to B, with flight paths, boats, zeppelins and your hearthstone

---

**Body:**

Hey everyone! I got tired of opening the flight map, squinting at the world map and doing the maths in my head
every time a quest sent me to the other side of the continent, so I made **Navegao!!**: a sat-nav for WoW Classic.

You tell it where you want to go (or several places, in the order you like) and it works out the fastest way **for
your character**: walking, the flight paths you actually know, boats and zeppelins, and your hearthstone if it's off
cooldown and home is on the way. Then an arrow takes you there leg by leg.

**What it does**

- **Routes with flights.** It knows every flight master and every leg, and learns which ones you have each time you
  open a flight map. It times your flights, so the estimates get better as you play.
- **Boats and zeppelins**, including the wait at the dock, to change continent or hop along a coast. Jumped off
  halfway? It notices and plans again from where you landed.
- **Hearthstone** when it's off cooldown and it saves time.
- **Walks that make sense:** near the start and the end it goes round mountains, cliffs and the sea, and can follow
  the roads (built from the game's own terrain, so it works everywhere from day one).
- **Several stops.** Alt-click the map, use the search box, or `/navegao add <x> <y>`. Reorder them as you like.
- **Every leg listed** under the map; click one and the map zooms to just that leg. The leg you're on is drawn
  bright, the rest dashed, so it's always clear which way to go now.
- **No freezes:** the route is planned again in the background when you land, reach a stop or take a flight, even
  long routes with lots of stops.
- **An arrow that follows the route** (to the flight master, then from the landing on), not a straight line to the
  end. In the air it counts the yards to where the flight lands. If you use **TomTom**, it feeds TomTom's arrow
  instead.
- **Search box:** type a few letters to jump to a quest in your log, a flight master, a dock, a dungeon entrance, a
  town or a zone. Enter to go, Shift to add as a stop.
- **Its own map** of the whole world, north up or turning with you, with quests, flight masters, dungeon entrances,
  your group and your corpse. With QuestieDB/Questie installed it also shows your quest objectives.
- **The route on the world map** too: walking in gold, flights in blue, hearthstone in violet.
- **Works with OpenMap:** on its seamless world map the whole route is drawn across every zone at any zoom,
  Alt-click adds a stop wherever you click, and Navegao has a button in OpenMap's menu to show or hide the route
  (right-click opens Navegao's window).
- **Meters or yards**, your choice (by default it goes by your realm's region).

**Good to know**

- Version 0.2.0, for now only for the **WoW: Forever** client. Other Classic flavours may come later.
- English and Spanish (my own client is in Spanish, so excuse any screenshot in Spanish).
- Works on its own, with TomTom, with OpenMap, and plays nicely with the rest of the
  [BakalaoStudios addons](https://www.curseforge.com/members/bakalaostudios/projects), like the quest addon
  [Completao!!](https://www.curseforge.com/wow/addons/completao-forever): its quests can send you there with Navegao
  (a whole quest route in one go), and a click on a quest pin on Navegao's map opens that quest in Completao.
- For other addon authors there's a small API: `NavegaoAPI.NavigateTo(mapID, x, y, "Title")`, and
  `NavegaoAPI.NavigateThrough(stops)` for many stops at once.
- Still to come: the Deeprun Tram, more roads, and timing the boats like the flights.
- Free and open source (GPLv3).

**Download**

- CurseForge: https://www.curseforge.com/wow/addons/navegao-forever
- GitHub: https://github.com/LechuckThePirate/Navegao

`/navegao` (or `/ngo`) opens the window.

Feedback is very welcome, especially weird routes ("why did it make me walk through that?"): a screenshot of the
window with where you were and where you wanted to go helps a lot. Thanks for reading!
