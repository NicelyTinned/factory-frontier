# Tutorial: make your own buildings

Buildings are data-driven. You normally do **not** need to edit `main.luau` to make a new extractor, conveyor, generator, battery or recipe machine. Add a definition to `building_defs.luau` and put its sprite in `spr/buildings/`.

## 1. Draw the sprite

The game uses 16 pixels per tile. Recommended transparent PNG sizes:

| Footprint | Sprite size |
|---|---:|
| 1 x 1 | 16 x 16 px |
| 2 x 2 | 32 x 32 px |
| 3 x 2 | 48 x 32 px |
| 4 x 3 | 64 x 48 px |

Save your image in `game/spr/buildings/`. For example, `game/spr/buildings/my_machine.png`.

The game loads one default texture and optional pre-rotated variants. The default art is stretched to the footprint; the renderer does not rotate the pixels for you.

## 2. Add a catalogue entry

Open `game/building_defs.luau`. It returns one Lua table containing all building definitions. Add a comma after the previous entry, then add your own table before the final closing brace:

```lua
{
    id = "my_machine",             -- unique internal ID
    name = "My Machine",           -- shop and inspector name
    short = "MM",                  -- small procedural label
    cost = 140,
    texture = "spr/buildings/my_machine.png",
    color = 0x6688aaff,             -- fallback color if the sprite is missing
    desc = "Describe what this machine does.",
    category = "Production",
    size = { w = 2, h = 1 },        -- measured in 16 px tiles
    machine = "recipe",
    power = { demandW = 90, priority = 2 },
    recipe = {
        inputs = { ore = 2 },
        outputs = {
            { item = "plate", count = 1, port = "plate_out" },
        },
        seconds = 2.0,
    },
    ports = {
        { id = "ore_in", role = "input", channel = "item",
          x = 0, y = 0, side = 2, accepts = { "ore" } },
        { id = "plate_out", role = "output", channel = "item",
          x = 1, y = 0, side = 0, accepts = { "plate" } },
    },
},
```

Keep the `id` unique. The `texture` path is relative to `game/`, not to the project root.

## 3. Pick a built-in machine behavior

| `machine` | What it does | Useful fields |
|---|---|---|
| `producer` | Creates one item on a timer | `product`, `interval`, output port |
| `belt` | Moves items from input to output | `speed`, input/output ports |
| `pipe` | Carries items straight through | `speed`, four directional port pairs |
| `splitter` | Sends items to connected outputs in rotation | `speed`, one input and multiple outputs |
| `router` | Chooses an output whose `accepts` filter matches the item | filtered output ports |
| `recipe` | Consumes buffered input items and creates recipe outputs | `recipe.inputs`, `recipe.outputs`, `recipe.seconds` |
| `seller` | Turns delivered items into Money | input port |
| `lab` | Turns delivered items into Research Points | input port |
| `generator` | Adds continuous electrical generation | `power.generateW` |
| `solar` | Adds generation scaled by daylight | `power.generateW`, `power.solar = true` |
| `battery` | Stores electrical energy | `storageJ`, `maxChargeW`, `maxDischargeW` |

For a basic mining building, copy the Extractor definition and change `id`, `name`, `product`, `interval`, `texture` and its port. For a machine that transforms items, use `machine = "recipe"` and change the recipe table.

## 4. Add power consumption or generation

Any definition can include a `power` table.

```lua
-- Machine that consumes 90 watts.
power = { demandW = 90, priority = 2 }

-- Generator that produces 600 watts.
power = { generateW = 600 }

-- Solar generator that varies with daylight.
power = { generateW = 520, solar = true }

-- Battery with 3.6 million joules of storage.
power = {
    storageJ = 3600000,
    maxChargeW = 500,
    maxDischargeW = 700,
    roundTripEfficiency = 0.92,
}
```

Use watts for rates and joules for storage. `priority` controls which consumers receive power first: higher numbers have higher priority. The current defaults use 3 for critical machines, 2 for normal equipment and 1 for optional equipment.

Connect the building to a generator using **WIRE**. Electrical links are separate from item ports. If a machine has no power connection, its `powerRatio` is normally 0 and power-dependent work pauses.

## 5. Place and test the building

1. Save `building_defs.luau` and the PNG file.
2. Run the project again so `game.load()` loads the updated catalogue and textures.
3. Open a new factory or load your save.
4. Open **SHOP** and buy the new building. It appears automatically because the shop and inventory read the catalogue.
5. Select it in **BUILD**, rotate it if needed and place it.
6. Use **INSPECT** to check its ports and power state. Use **GRID** to inspect the network.

Building definitions are available to the shop automatically. Buildings that include a `tech = "some_tech_id"` field are locked until a matching research entry is added to the `TECH` table near the top of `main.luau`; that research entry's `unlocks` field must equal the building ID.

## 6. Understand item ports

Port coordinates are tile offsets from the building's top-left corner at rotation 0. Direction values are:

- `0`: east
- `1`: south
- `2`: west
- `3`: north

A port's `x` and `y` identify the tile it belongs to. `side` identifies which direction the port faces. An output connects to an adjacent input facing the opposite direction. The optional `accepts` list restricts which item types may enter or leave a port.

For a 2 x 2 building, a second west-facing inlet on the lower tile could be:

```lua
{ id = "ore_in_bottom", role = "input", channel = "item",
  x = 0, y = 1, side = 2, accepts = { "ore" } },
```

The runtime rotates the full footprint and the port offsets together. Make sure each port's `x` and `y` stays inside the unrotated footprint.

## 7. When you need a completely new machine behavior

The data-driven definitions cover the behaviors listed above. For something entirely new, add the behavior to `updateFactory(dt)` for timed work or to `routeItem(item, dt)` for item arrival/transport. Add a matching draw branch in `drawBuilding(b)` if the machine needs a custom procedural visual; otherwise use a sprite texture.

The existing definitions are useful examples: `foundry` shows a large multi-port recipe machine, `assembly_plant` shows multiple inlets, and `sorting_hub` shows output filtering.
