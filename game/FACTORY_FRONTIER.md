# Factory Frontier

Factory Frontier is a touch-friendly factory-building sandbox made with the tiny-engine Luau API. The world is a 1000 x 1000 grid of 16-pixel tiles.

## Start a factory

A new factory starts as an **empty site** with $650 and no buildings in inventory. Open **SHOP** to buy your first structures. A practical first setup is:

1. Buy a Geothermal Power Plant, an Extractor, a Conveyor and a Market Dock.
2. Place the power plant, extractor, conveyor and Market Dock. Use **WIRE** to connect every powered machine into the same electrical network. You can connect each machine directly to the generator or daisy-chain cables between buildings.
3. Place the conveyor next to the extractor output and the Market Dock next to the conveyor output. Item ports connect automatically when they touch and face one another.
4. Open **GRID** to check generation, demand, cable capacity, stored energy and brownouts.

The starting factory is intentionally empty. Existing building definitions remain in the shop as examples and can be extended or replaced by custom definitions.

## Main controls

- Drag the map to pan. Pinch to zoom. The `+`, `-` and `1:1` buttons also control zoom.
- **BUILD**: choose an owned building, rotate with `R` or `ROTATE`, then tap the intended top-left tile.
- **DELETE**: tap any tile in a building to return the whole building to inventory.
- **WIRE**: tap two buildings to connect or disconnect their power-grid cable. Cable range is 24 tiles. Cables do not replace item ports.
- **EDIT**: select a building, then tap its new top-left tile to move its entire footprint.
- **INSPECT**: inspect footprint, rotation, ports, recipe buffers and power state.
- **GRID**: open the live electrical dashboard (`G`).
- **SHOP**: buy buildings. **RESEARCH**: unlock research-gated buildings. **SAVES**: manage named saves.
- Building: pick a building in the left drawer, tap the map to preview it, rotate (ROTATE or R) if needed, then tap it again or press PLACE. QUICK places on one tap.
- Save names: use the on-screen keyboard (BACKSPACE included) or a physical keyboard.
- Keyboard shortcuts: `B` build, `D` delete, `W` wire, `E` edit, `I` inspect, `R` rotate, arrow keys pan, `Escape` opens the menu.

## Electricity

The electrical simulation uses real power and energy units:

- **Watt (W)** is power, or energy transferred per second.
- **Joule (J)** is stored or consumed energy.
- `energyJ = powerW * seconds`.
- 1 kW = 1,000 W; 1 kWh = 3,600,000 J.

Buildings can generate power, consume power or store energy. Buildings connected by WIRE belong to one electrical network. Each new cable has a 1,800 W transmission capacity. Efficiency varies with cable length, from about 99.5% on short runs to about 98.5% at the 24-tile range limit. Network capacity limits delivery and cable efficiency creates transmission losses.

The included power structures are:

- **Geothermal Power Plant**: steady 1,200 W generation.
- **Solar Array**: up to 520 W, varying with the in-game day/night cycle.
- **Battery Bank**: 3,600,000 J capacity, 500 W maximum charge rate, 700 W maximum discharge rate, 92% round-trip efficiency.

Machines declare `power.demandW`. Higher `power.priority` values are served first. A fully supplied machine runs normally; partial power slows its production or transport; a fully unpowered machine pauses. A battery absorbs spare generation and discharges during shortages. The GRID screen shows generation, load, delivered power, storage, network capacity and estimated losses.

See `POWER_SYSTEM.md` for the power-definition fields and simulation details.

## Production and research

Items move physically between compatible, adjacent item ports. The included examples cover extraction, belts, pipes, splitters, routing, recipes, selling and research. Smelters turn ore into plates; assemblers combine plates into gears; the Foundry creates plates and slag; the Research Lab converts goods into Research Points.

Research unlocks selected structures. Buildings without a `tech` field are available immediately in the shop.

## Assets

- `spr/grass_1.png` through `spr/grass_4.png`: 16 x 16 grass variants.
- `spr/buildings/`: optional building textures. Missing textures use procedural fallback art.
- `mus/bgm_normal.wav`: looping background music.
- `spr/deco_*.png`: grass decorations. `spr/cloud_shadow_*.png`: tileable cloud-shadow textures.
- `snd/*.wav`: ui_click, build, cash, delete, error, wire, wire_cut, research, upgrade, buy, power_low. Missing sound files are ignored.
- `tools/`: scripts that regenerate the sprites and sound effects.

Texture paths are relative to the `game/` directory. Building textures should normally be 16 pixels per footprint tile; for example, a 2 x 2 building uses 32 x 32 pixels.

## Saves

Named saves, autosaves, buildings, item buffers, cable characteristics and battery charge are persisted. The save loader remains compatible with older version-2 factory saves; new saves use version 3.
