# made four Saga

World of Warcraft: Forever addon – **Enhanced Questing Experience**. A live leveling plan for your character: the next
step, the way there on the world map and the minimap, your quests in the order the plan does them, dungeons you are
ready for.

Saga needs [made four Data](https://github.com/tobaznbg/madefour-data): plans come in through it (from the made four app
or as text), and Saga's game state for planning goes out through it – only if you allowed the automatic sync.

**Install:** the made four app installs and updates Saga together with made four Data and made four Recorder.

## Commands

- `/m4-saga` – the list of commands
- `/m4-saga einstellungen` – settings (also Shift-click on the minimap button)
- `/m4-saga plan` – the plan window
- `/m4-saga guide` – the step window on / off; `/m4-saga skip`, `/m4-saga back` – step forward / back
- `/m4-saga guides` – active guides, pick one (`/m4-saga guides 2`)
- `/m4-saga karte` – the route on the world map on / off

## Structure

- `core/` – start, language, the bridge to made four Data, garbage-free positions and quest objectives, commands
- `data/` – built-in data (flight points)
- `sense/` – what the game tells (flights, quest times, kills, drops)
- `logic/` – the guide without its windows: quest and step state, navigation, moving through the plan, the guides,
  dungeons and runs, levels against the plan, step texts
- `map/` – the route on the world map and the minimap, nameplate symbols
- `ui/` – `kit` (window parts), `hud` (step window, quest list, banner), `menu` (plan window, settings), `dialogs`
- `locale/` – translations (the code is English)
- `dev/` – development commands (`/m4-saga dev`), left out of releases

## Tests

LuaJIT (Lua 5.1 like the game), from this folder:
`luajit tests/load_test.lua && luajit tests/geo_test.lua && luajit tests/questarea_test.lua && luajit tests/steptext_test.lua && python3 tests/locale_check.py && python3 tests/toc_check.py`
(the load test loads made four Data and made four Recorder from the neighbouring folders).
