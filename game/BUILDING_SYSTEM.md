# Factory Frontier: building definitions and port system

Buildings are data-driven. The catalogue is in `building_defs.luau`; placement, collision, rotation, drawing, inspection and routing read the same definitions.

## Footprints and placement

Every definition has a tile footprint such as `size = { w = 3, h = 2 }`. Tiles are 16 x 16 world pixels. The placement anchor is the top-left tile at rotation 0; the runtime rotates both the footprint and port offsets. Placement, rotation and moving validate every tile in the footprint.

Ordinary buildings use tap-to-preview placement. Item Pipe and Fluid Pipe support drag auto-build: each drag segment is laid as an axis-aligned connected path, with one elbow where a segment changes axis. Runs stop at occupied tiles or when stock is depleted. Existing tiles of the selected pipe type can be traversed without consuming another pipe.

## Textures and procedural art

A definition may provide a PNG texture relative to `game/`, for example `texture = "spr/buildings/my_machine.png"`. Directional machines can also provide `textureRotations` for east, south, west and north artwork. Sprites are authored at the native pixel footprint so the visual silhouette matches the occupied tiles. Where a texture is absent, the renderer uses procedural fallback art.

Item and Fluid Pipes use a dedicated 16-sprite connection atlas per channel. Their live neighbour mask selects a cap, straight, elbow, tee or cross sprite each frame. The art is separate for rusty item pipes and blue fluid pipes.

Night lighting is sampled into the terrain and building sprite tints in world space. The camera flashlight follows the camera centre; Lamp Posts add a warm radial field, and Floodlights add a directional fan field. There is no full-screen dark rectangle or large circular glow painted over the finished scene.

## Port definitions

Ports are tile-relative and have a `channel` (`"item"` or `"fluid"`):

```lua
ports = {
    {
        id = "ore_in",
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
        x = 1,
        y = 0,
        side = 0,
        accepts = { "plate" },
    },
}
```

Port fields:

- `id`: unique port name inside a building definition.
- `role`: `input` or `output`.
- `channel`: `item` or `fluid`. A connection only works when both ports use the same channel.
- `x`, `y`: tile offset from the building's unrotated top-left corner.
- `side`: outward direction (`0=east`, `1=south`, `2=west`, `3=north`).
- `accepts`: optional list of item kinds accepted by this port.

An output connects to an adjacent input facing the opposite direction. Ports are spatial and automatic; electrical wires are a separate system. The inspector shows port names, channel and facing. Multi-tile producers use `perimeterOutputs(id, channel, accepts, width, height)` to place outputs on all exposed edge tiles. This is important: a port inside a building footprint cannot reach a pipe because the next tile is still occupied by the building itself.

## Pipe routing and visibility

`Item Pipe MK1` and `Fluid Pipe MK1` each expose four input and four output ports on their own channel. On arrival, a pipe checks connected exits other than the side the packet entered from. It prefers continuing straight; when straight ahead is not connected, it chooses a connected turn. At a junction, connected alternatives are selected in round-robin order. The pipe does not require the player to rotate each tile to build a corner.

Moving packets inside pipes are hidden in the normal world view. When a pipe is selected with **INSPECT**, its inspector reports the kinds and counts currently flowing through it. Fluid Tanks report their stored amount.

## Built-in machine behaviors

| `machine` | Behavior |
|---|---|
| `producer` | Creates `product` at a connected output on `interval`. Use `productChannel = "fluid"` for fluid products. |
| `pipe` | Moves packets through connected four-way ports on the definition's channel. |
| `splitter` | Sends packets across connected outputs in round-robin order. |
| `router` | Selects connected outputs whose `accepts` filter matches the packet kind. |
| `recipe` | Buffers accepted item or fluid inputs and runs once all required output ports are connected. |
| `seller` | Consumes incoming item packets and adds Money. |
| `lab` | Consumes incoming item packets and adds Research Points. |
| `fluid_tank` | Consumes incoming fluid packets and stores them up to `fluidCapacity`, with a mixed fluid temperature. |
| `steam_turbine` | Consumes steam packets into a thermal buffer, generates power while the buffer is hot, and emits hot-water condensate. |
| `generator` | Produces electrical power. Use `power.wind = true` for wind variation. |
| `pole` | Relays outgoing power links; `power.wireReach` sets its range. |
| `light` | Adds cosmetic lighting at night through `lightRadius` and `lightColor`. |

Recipes use input counts and output ports:

```lua
recipe = {
    inputs = { ore = 1 },
    outputs = {
        { item = "plate", count = 1, port = "plate_out" },
    },
    seconds = 1.0,
}
```

## Current progression catalogue

Starter buildings: Item Pipe MK1, Fluid Pipe MK1, Coal Extractor MK1, Van Depot MK1, Wind Turbine MK1, Research Center MK1 and Electric Pole MK1. The starter pole supports two visual wire colors and 14-tile reach.

Research-gated additions include Iron Extractor MK1 and Smelter MK1 (Metalworks), Water Pump MK1 and Water Tank MK1 (Waterworks), Assembler (Mechanical Assembly), Splitter (Smart Routing), Foundry (Heavy Foundry), Assembly Plant (Industrial Assembly) and Sorting Hub (Item Routing Matrix). Lamp Post and Floodlight are cosmetic lighting structures.

Legacy definitions remain hidden in the catalogue only so old saves can be migrated or retained. They are not shown in the shop.

## Add a building

1. Add a unique definition to `building_defs.luau` with `id`, `name`, `cost`, `size`, `machine` and `ports`.
2. Choose a built-in machine behavior or add a case to `routeItem()` / `updateFactory()` in `main.luau`.
3. For a research-gated building, set `tech` to a matching ID in the `TECH` table.
4. Add `power` fields if the building consumes, generates or stores electricity. To add a relaying pole, set `machine = "pole"` and `power.wireReach`.
5. Start a new factory or load a save. The shop, inventory, footprint checks, renderer, inspector and routing system read from the catalogue.

See `CUSTOM_BUILDINGS_TUTORIAL.md` and `POWER_SYSTEM.md` for more examples.

## Thermal fluids and Tier II

Fluid packets carry `temperatureC` in Celsius. New fluid packets default to 16 C for cold water, 82 C for hot water and 125 C for steam. Packets and stored tank contents slowly drift toward the 20 C ambient temperature. The base decay rate is 0.0018 per second; MKII fluid pipes and insulated MKII tanks reduce heat loss. Steam condenses to hot water below 55 C, and hot water cools into cold water below 42 C. The fluid-pipe, tank and turbine inspectors show a temperature meter.

Recipes may now accept fluid-channel packets as inputs and emit fluid outputs with an explicit temperature:

```lua
recipe = {
    inputs = { cold_water = 1 },
    outputs = {
        { item = "hot_water", count = 1, port = "hot_out", channel = "fluid", temperatureC = 82 },
    },
    seconds = 1.65,
}
```

The Tier II thermal chain is:

1. **Water Extractor MK1** supplies cold water from a powered well.
2. **Water Heater MK1** turns cold water into 82 C hot water. Use it to prime the first hot-water line.
3. **Boiler MK1** consumes one cold-water packet and one hot-water packet per cycle. It emits 125 C steam and a cooled cold-water return. Both output ports must be connected before a recipe cycle can start.
4. **Steam Turbine MK1** consumes steam, generates up to 560 W while its steam buffer is supplied, and returns hot condensate through its `hot_out` port. Route that hot water back to the boiler's hot input. The boiler's cold return can be routed back to its cold input; the extractor provides initial fill and makeup water.

Use the temperature meter while routing fluids: long uninsulated runs cool more quickly, and steam below the turbine's 76 C operating threshold produces no turbine power. Fluid Pipe MK2 and Water Tank MK2 are the thermal-insulation upgrades.

**Advanced Industry** unlocks MKII coal/iron extractors, a faster MKII smelter, faster item/fluid pipes, a larger wind turbine and longer-range electric poles. **Thermal Engineering** requires Waterworks and Advanced Industry. **Steam Power** follows Thermal Engineering.

MKII output and throughput are deliberately stronger but carry higher purchase and power costs. The extractors and smelter trade a roughly 50-65% throughput improvement for substantially higher power draw; pipe speed, storage capacity and wire reach also increase with the tier.
