# Deep Time: Hominin Paths

![Screenshot](screenshot.png)

A small Godot 4 experiment about early hominins roaming the East African Rift Valley, starting around 3.2 Ma. You move a band across the map, look for food and water during dry seasons, pick up things like flint or ochre, try not to get mauled by predators, and pass the lineage on to the next generation.

Everything in here is procedural (terrain, 3D figures, wildlife), so there are no external assets and the whole thing is mostly a few GDScript files. It's still rough around the edges and more of a sandbox than a finished game.

## Running it

Open the project in Godot 4.7 (`GL Compatibility` renderer) or run `./run` (set `GODOT_BIN` if your Godot 4 binary isn't on `PATH`).

You can also use the `Makefile`:

- `make run` — run the game natively via `./run`
- `make test` — run the headless navigation and gameplay regression tests
- `make web-templates` — download and install the Godot Web export templates matching your installed Godot version
- `make web` / `make web-debug` — export the `Web` preset to `build/web/index.html`
- `make serve-web` — build the Web export if needed and serve `build/web` locally via `./run-web.command` (with the COOP/COEP headers Godot needs)
- `make clean` — remove `build/`
- `make help` — list all targets

## AI Policy

100% vibe coded

## License

GPLv3

