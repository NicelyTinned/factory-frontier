# Factory Frontier 1.3.2

Factory Frontier is a touch-friendly factory-building sandbox built with Luau and the game runtime API. The world is a 1000 x 1000 grid of 16-pixel tiles.

**Publisher: NicelyTinned**

## Your first factory

A new factory starts with **$650** and a starter kit in your build inventory:

| Building | Starter stock | Purpose |
|---|---:|---|
| Item Pipe MK1 | 16 | Moves solid items through connected pipe runs. Rusty starter tier. |
| Fluid Pipe MK1 | 10 | Moves water and other fluids on a separate channel. |
| Coal Extractor MK1 | 1 | Produces coal for selling and research. |
| Van Depot MK1 | 1 | Sells delivered items for Money. |
| Wind Turbine MK1 | 1 | Starter power generation. Output changes with wind. |
| Research Center MK1 | 1 | Converts delivered materials into Research Points. |
| Electric Pole MK1 | 6 | Relays one-way power wires up to 14 tiles away; supports two visual wire colors. |

A simple opening setup is: place the wind turbine, connect it to an electric pole, then run one-way wires from that pole to the coal extractor, van depot and research center. Put an item pipe next to the coal extractor output and connect it to the van depot or research center input. Item ports connect automatically when adjacent and facing each other. Power cables and item/fluid pipes are separate systems.

The starter wind turbine produces enough power for the initial machines under normal conditions. Wire direction and reach still matter: an unpowered pole cannot relay power, and a wire only carries power from its source end to its destination end.

## Main controls

- Drag the map to pan. Pinch to zoom. The `+`, `-` and `1:1` buttons also control zoom.
- **BUILD**: choose an owned building, then tap to preview and tap again to place. `R` or **ROTATE** changes orientation. QUICK places on the first tap.
- **Pipe auto-build**: select Item Pipe or Fluid Pipe, then drag across the map. On release, the game lays one connected Manhattan path between the start and end tiles, using at most one elbow. Runs stop at occupied tiles or when you run out of pipe stock.
- **DELETE**: tap any tile in a building to return the whole building to inventory.
- **WIRE**: tap a generator, battery or electric pole, then tap a destination. Connections are one-way. The source's reach is shown while selecting a destination. Generators and batteries have a default 6-tile reach; Electric Pole MK1 has 14-tile reach.
- **Wire colors**: while using WIRE, tap the color control to switch between amber and blue. Colors are visual labels, not separate electrical grids.
- **EDIT**: select a building, then tap its new top-left tile to move its entire footprint.
- **INSPECT**: inspect ports, pipe contents, stored fluid, recipes and power state. Moving packets are hidden inside pipes during normal play and are listed only in the inspector.
- **GRID**: open the live electrical dashboard (`G`).
- **SHOP**: buy buildings. **RESEARCH**: unlock advanced buildings. **SAVES**: manage named saves.
- **Flashlight**: use the on-screen toggle or press `F`. Night is much darker; the camera flashlight changes the brightness of terrain and building sprites around the camera, rather than drawing a screen overlay. Lamp Posts illuminate nearby ground with a warm radial field; Floodlights illuminate a directional fan. Neither uses grid power.
- Keyboard shortcuts: `B` build, `D` delete, `W` wire, `E` edit, `I` inspect, `R` rotate, `F` flashlight, arrow keys pan, `Escape` opens the menu.

## Starter progression

Coal is your first material. Send it to the Van Depot to earn Money, or feed it into the Research Center for Research Points. Use research to expand:

| Research | Unlocks |
|---|---|
| Metalworks | Iron Extractor MK1 and Smelter MK1; ore becomes metal plates. |
| Waterworks | Water Pump MK1 and Water Tank MK1; water travels through fluid pipes. |
| Mechanical Assembly | Assembler and gear production. |
| Smart Routing | Splitter for branching item lines. |
| Heavy Foundry | Foundry for plates and slag. |
| Industrial Assembly | Larger Assembly Plant. |
| Item Routing Matrix | Sorting Hub with filtered outputs. |

The shop also includes Lamp Posts and Floodlights. These are cosmetic and are useful for lighting larger factory areas at night.

## Pipes, ports and production

Item Pipes and Fluid Pipes are distinct one-tile buildings. Each has four inputs and four outputs on its own channel. Pipes prefer to keep moving straight, but when the straight exit is unavailable they route into any connected side other than the side they entered from. This allows elbows, corners and junctions without rotating individual pipe tiles.

The item channel carries coal, ore, plates, gears and slag. The fluid channel currently carries water into Fluid Tanks. Port connections are spatial and automatic: an output must touch an input facing back toward it, and both ports must use the same channel. The **INSPECT** panel shows packets currently inside a selected pipe; packets are not drawn on pipes in the world view.

## Electricity

The electrical simulation uses watts (W) for power and joules (J) for stored energy. `energyJ = powerW * seconds`. Each cable has a 1,800 W transmission capacity and length-based efficiency. Consumers are supplied by priority. A machine without a directed path from a live generator or charged battery does not receive power.

Every cable is a one-way edge from the building selected first to the building selected second. Poles relay power along outgoing links. The wire color can be amber or blue, but color is currently a visual label only; both colors share the same electrical network and capacity rules.

See `POWER_SYSTEM.md` for the power model and `BUILDING_SYSTEM.md` for ports and machine behavior.

## Assets and saves

- `spr/grass_1.png` through `spr/grass_4.png`: 16 x 16 grass variants.
- `spr/buildings/`: native-footprint pixel-art building sprites with pre-rotated facing variants. Footprints now vary from 1x1 poles/splitters to 4x3 assembly plants; starter machines are deliberately non-square where their design benefits from it.
- `spr/pipes/item_0.png` through `item_15.png`, and `fluid_0.png` through `fluid_15.png`: every connection mask for both pipe types, including straight, corner and junction shapes.
- Night lighting is sampled in world coordinates and applied directly to terrain and building sprite tints.
- `spr/deco_*.png`, `spr/cloud_shadow_*.png`: meadow decorations and cloud-shadow textures.
- `mus/bgm_normal.wav`: looping background music.
- `snd/*.wav`: UI and gameplay sound effects. Missing sound files are ignored.
- `tools/generate_sprites.py`: Pillow source for the building, pipe and light sprite families. Run it from any Python environment with Pillow installed. Existing sound generation tools remain unchanged.

New saves use payload version 4. Older saves migrate conveyors, turbo belts and the previous item pipe into Item Pipe MK1; old extractors become Iron Extractor MK1; sellers and labs become Van Depot and Research Center. Old ore-extractor saves receive Metalworks access so their migrated machines remain usable. Old power links are oriented away from available generators/batteries where possible; links beyond the new source reach are removed and should be rebuilt through poles. Because several starter building footprints grew in 1.3.2, buildings in tightly packed 1.3.1 saves may overlap after loading; use EDIT to move any affected building to a clear footprint.
