# Tutorial: make your own buildings

Buildings are data-driven. Add a definition to `building_defs.luau`; most new extractors, sellers, research machines, pipe variants, poles and lights do not need a new UI implementation.

## 1. Catalogue example

```lua
{
    id = "my_machine",
    name = "My Machine MK1",
    short = "MM",
    cost = 140,
    color = 0x6688aaff,
    desc = "Describe what this machine does.",
    category = "Production",
    size = { w = 2, h = 1 },
    machine = "recipe",
    power = { demandW = 90, priority = 2 },
    recipe = {
        inputs = { ore = 2 },
        outputs = { { item = "plate", count = 1, port = "plate_out" } },
        seconds = 2.0,
    },
    ports = {
        { id = "ore_in", role = "input", channel = "item", x = 0, y = 0, side = 2, accepts = { "ore" } },
        { id = "plate_out", role = "output", channel = "item", x = 1, y = 0, side = 0, accepts = { "plate" } },
    },
},
```

Port coordinates are tile offsets from the top-left corner at rotation 0. Direction values are east=0, south=1, west=2 and north=3. The runtime rotates the footprint and port offsets together.

## 2. Item and fluid channels

Every port should declare a channel. Use `channel = "item"` for coal, ore, plates, gears and slag; use `channel = "fluid"` for water or another fluid. An output only connects to an adjacent input when their channels match and the input accepts the packet kind.

An item pipe definition uses `machine = "pipe"`, `channel = "item"` and four input/output ports, one for each side. A fluid pipe uses the same port layout with `channel = "fluid"`. Pipe routing prefers straight ahead and uses another connected exit when the straight side is unavailable, so corners and branches work without rotating the pipe tiles. Dragging while a pipe is selected auto-builds a connected path; stock is consumed once for each newly placed tile.

Packets inside pipes are hidden in normal play. The inspector shows the kinds and counts inside the selected pipe. This is deliberately different from item previews drawn over every pipe tile.

## 3. Built-in behaviors

| `machine` | Behavior | Useful fields |
|---|---|---|
| `producer` | Creates a product on a timer. | `product`, `interval`, `productChannel`, output port |
| `pipe` | Carries packets through four-way connections. | `channel`, `speed`, directional ports |
| `recipe` | Buffers inputs and creates outputs. | `recipe.inputs`, `recipe.outputs`, `recipe.seconds` |
| `seller` | Converts delivered items into Money. | item input ports |
| `lab` | Converts delivered items into Research Points. | item input ports |
| `fluid_tank` | Stores fluid packets. | fluid input ports, `fluidCapacity` |
| `generator` | Supplies electricity. | `power.generateW`, optional `power.wind` |
| `pole` | Relays outgoing power links. | `power.wireReach`, optional `power.wireColors` |
| `light` | Adds night lighting without grid demand. | `lightRadius`, `lightColor` |

## 4. Add power

```lua
-- Consumer
power = { demandW = 90, priority = 2 }

-- Wind generator
power = { generateW = 430, wind = true }

-- Relay pole with fourteen-tile range and two visual colors
power = { wireReach = 14, wireColors = 2 }
```

WIRE connections are one-way: the first selected building is the source, and the second is the destination. Generators and batteries use a default reach of six tiles. Poles can relay power only after a live directed path reaches them. Wire colors are visual labels, not separate electrical networks.

## 5. Research and lighting

For a research-gated building, set `tech` to an ID in the `TECH` table near the top of `main.luau`. A building's `isUnlocked` check uses that shared research ID, so one research can unlock multiple buildings. For a cosmetic light, use `machine = "light"`, a `lightRadius` in tiles and a `lightColor` value. Light buildings and the camera flashlight do not consume electricity.

## 6. Test in the game

1. Save `building_defs.luau` and any texture file under `spr/buildings/`.
2. Run the project in the Tiny Engine runtime.
3. Start or load a factory, buy/select the building, and inspect its ports.
4. Connect compatible ports and verify the correct channel and machine behavior.
5. Use WIRE and GRID to verify directed power delivery, then inspect the building at night to see any cosmetic light effect.
