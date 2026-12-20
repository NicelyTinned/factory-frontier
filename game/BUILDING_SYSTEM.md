# Factory Frontier: building definitions and port system

Buildings are data-driven. The catalog is in `game/building_defs.luau`; placement, collision, rotation, drawing, inspection and item routing all read the same definition.

## 1. Footprints

Every definition has a tile footprint:

```lua
size = { w = 3, h = 2 }
```

The dimensions are measured in map tiles, not pixels. The tile size is exactly `16x16` world pixels, matching the grass textures. A `3x2` footprint therefore occupies `48x32` world pixels before zoom. `2x4`, `3x3`, `4x5`, and other positive integer footprints work the same way.

The placement tile is the building's top-left tile at rotation 0. The runtime rotates the footprint and every port together. For 90-degree rotations, the occupied width and height swap. Placement, rotation and moving check every tile in the footprint, not only the anchor tile.

## 2. Building textures and previews

Every building can use a PNG texture from `game/spr/`. The catalog already assigns a standard path to each built-in building:

```lua
texture = "spr/buildings/conveyor.png",
```

Put the matching PNG at `game/spr/buildings/conveyor.png`. Use a transparent background where needed. The recommended native image size is the footprint in tiles multiplied by 16 pixels: a `1x1` building is `16x16`, a `2x2` building is `32x32`, and a `3x2` building is `48x32`. The renderer scales the image to the building footprint, so other image sizes still work.

The same texture is used for the placed building, the translucent placement ghost, the build-inventory icon, and the shop-card icon. Icons preserve the building's footprint aspect ratio. If a texture is missing, the game keeps using its procedural colored building art and short text icon.

The renderer does not rotate image pixels. A single `texture` is stretched into the rotated footprint. For art that must face the correct direction, add optional pre-rotated images:

```lua
texture = "spr/buildings/conveyor.png",
textureRotations = {
    east = "spr/buildings/conveyor_east.png",
    south = "spr/buildings/conveyor_south.png",
    west = "spr/buildings/conveyor_west.png",
    north = "spr/buildings/conveyor_north.png",
},
```

The `texture` is the fallback for any direction without a matching entry. Icons use the east/default texture. For rectangular buildings, make each rotated image match the rotated footprint dimensions. Texture paths are relative to the `game/` folder.

## 3. Port definitions

Ports belong to the building definition and use tile offsets from its unrotated top-left tile:

```lua
ports = {
    {
        id = "ore_in_top",
        role = "input",
        channel = "item",
        x = 0,
        y = 0,
        side = 2,
        accepts = { "ore" },
    },
    {
        id = "plate_out",
        role = "output",
        channel = "item",
        x = 2,
        y = 0,
        side = 0,
        accepts = { "plate" },
    },
}
```

Port fields:

- `id`: unique name inside the building definition. Recipes can target an output by this name.
- `role`: `input` or `output`.
- `channel`: currently the item simulation supports `item` ports.
- `x`, `y`: tile offsets from the top-left corner at rotation 0.
- `side`: outward-facing side: `0=east`, `1=south`, `2=west`, `3=north`.
- `accepts`: optional item-kind filter. Omit it to accept any item kind.

A port sits on a tile in the building's footprint. For a connection, an output port's adjacent tile must contain a building input port facing back toward the output. The ports must both be on the `item` channel, and the input must accept the moving item's kind. Connections are spatial and automatic; the separate WIRE tool still draws the game's cable links.

A building may have any number of input and output ports, including several ports on different tiles of the same edge. The inspector shows port names, positions and facing after rotation. Selected buildings show cyan input markers and orange output markers.

## 4. Built-in machine behaviors

A definition's `machine` selects a runtime behavior:

| `machine` | Behavior and useful definition fields |
|---|---|
| `producer` | Periodically creates `product` at a connected output port; set `interval` |
| `belt` | Moves an item from its input to its output; set `speed` |
| `pipe` | Four-way conduit; keeps an item travelling in its incoming direction |
| `splitter` | Sends each item to the next connected output port in round-robin order |
| `router` | Selects a connected output port whose `accepts` filter matches the item kind |
| `recipe` | Buffers items from input ports and runs a recipe when its inputs and every required output connection are ready |
| `seller` | Consumes incoming items and adds Money |
| `lab` | Consumes incoming items and adds RP |

A recipe looks like this:

```lua
recipe = {
    inputs = { plate = 2, ore = 1 },
    outputs = {
        { item = "gear", count = 1, port = "gear_out" },
        { item = "slag", count = 1, port = "slag_out" },
    },
    seconds = 1.25,
}
```

Each recipe input is a physical item count stored in the machine's internal buffer. Each output entry names the item to create, the amount, and optionally the exact output port. A recipe waits instead of consuming its inputs until all listed outputs have compatible, connected ports. This is useful for by-products such as the Foundry's slag.

## 5. Add a new building

1. Add a definition to `building_defs.luau` with a unique `id`, `name`, `cost`, `size`, `machine`, and `ports`.
2. Choose one of the built-in machine behaviors above. For a recipe machine, define `recipe.inputs`, `recipe.outputs`, and `recipe.seconds`.
3. If it should be research-locked, set `tech = "your_tech_id"` and add a matching entry to `TECH` in `main.luau` whose `unlocks` field is the building ID.
4. Start a new factory or load a save. The shop, build inventory, footprint checks, renderer, port markers, inspector and routing system pick up the definition automatically.

For a custom behavior that does not fit these machine types, add a new machine case to `routeItem()` and/or `updateFactory()` in `main.luau`. The footprint and port system itself does not need to be rewritten.

## 6. Included examples

- `Extractor`, `Market Dock`, `Research Lab`, `Smelter`: `2x2`. `Assembler`: `3x2`. Conveyor, Turbo Belt, Splitter and Item Pipe stay `1x1`.
- `Foundry`: `3x3`, two west-side ore inputs, east-side plate and slag outputs.
- `Assembly Plant`: `4x3`, two separate plate inputs, one gear output.
- `Sorting Hub`: `3x4`, four input offsets and four item-filtered output offsets.
- `Item Pipe`: `1x1`, four input and four output ports.

The building save payload stores the building type, anchor tile, rotation, machine buffers and routing cursor. Port layouts are read from the catalog when a save is loaded, so saved factories retain the current definitions.

Built-in texture filenames are `extractor.png`, `conveyor.png`, `seller.png`, `lab.png`, `smelter.png`, `assembler.png`, `fast_belt.png`, `splitter.png`, `pipe.png`, `foundry.png`, `assembly_plant.png`, and `sorting_hub.png`, all under `game/spr/buildings/`.


## 7. Custom building tutorial

For a step-by-step guide to drawing sprites, adding catalogue entries, choosing machine behaviors, wiring item ports and assigning electrical demand/generation/storage, see `CUSTOM_BUILDINGS_TUTORIAL.md` and `POWER_SYSTEM.md`.

## Placement flow and gauges

- Build mode is a two-step flow: pick a building in the drawer, tap the map to preview it (the tapped tile is the middle of the footprint), rotate with ROTATE or `R`, then tap the preview again, press PLACE, or press Enter. Escape or CANCEL drops the preview. The QUICK toggle in the drawer places on the first tap instead (handy for belts).
- A building definition may include `gauge = { x, y, w, h }`, a pixel rectangle inside its sprite that the game fills with the live battery charge.
