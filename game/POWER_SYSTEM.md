# Electrical grid reference

## Core units

- `generateW`: generator output in watts (joules per second).
- `demandW`: machine demand in watts.
- `energyJ`: battery state of charge in joules.
- `storageJ`: maximum battery capacity in joules.
- `maxChargeW` / `maxDischargeW`: battery power limits.

Energy changes with frame time: `energyJ = powerW * seconds`. The simulation uses the frame delta so charging and discharging are smooth.

## Power definitions

A consumer can declare:

```lua
power = { demandW = 90, priority = 2 }
```

A generator can declare:

```lua
power = { generateW = 430, wind = true }
```

A relay pole can declare:

```lua
power = { wireReach = 14, wireColors = 2 }
```

A battery can declare:

```lua
power = {
    storageJ = 3600000,
    maxChargeW = 500,
    maxDischargeW = 700,
    roundTripEfficiency = 0.92,
}
```

## Directed wires and reach

The **WIRE** tool creates a directed connection. Tap the source building first, then the destination. Electricity flows only from the first building to the second; it does not flow backwards. To branch power, create additional outgoing connections from the same source or pole. Poles can relay power along their own outgoing links, but an unpowered pole cannot create a live network on its own.

Reach is measured in Euclidean tile distance between building centers. Generators and batteries have a default reach of 6 tiles. Electric Pole MK1 has 14-tile reach. The source's range is shown while choosing the destination. If a destination is out of range, place a pole between the two points and connect the chain in the correct direction.

Each link has `maxW = 1800` and an efficiency derived from length. Consumers are supplied from live generators and charged batteries along directed paths. The allocator uses connected components for dashboard grouping, but only follows outgoing edges when deciding which buildings can receive power.

Two wire colors are available: amber and blue. They are visual labels to help distinguish links. They do **not** create electrically isolated networks; both colors share the same power allocation and cable capacity rules.

## Power allocation

The allocator:

1. Groups buildings connected by wire endpoints for dashboard display.
2. Starts reachability from live generators and charged batteries.
3. Follows wires only from `from` to `to`.
4. Totals generation, consumer demand, battery capability and link capacity.
5. Supplies consumers by descending `power.priority` (equal priorities use building ID order).
6. Scales powered production and transport by `powerRatio`, from 0 to 1.
7. Charges batteries from surplus generation and discharges them for shortages.
8. Reports delivery, storage, losses and outages on the GRID screen.

Typical priorities are 3 for critical production, 2 for normal equipment and 1 for optional equipment. The current model aggregates cable capacity and average efficiency within a group; it is not a full nodal voltage/current solver.

## Starter power plan

Wind Turbine MK1 provides the initial generation. Place an Electric Pole MK1 within six tiles of the turbine, connect turbine -> pole, and then add directed links from the pole to starter machines or to other poles. The pole extends the next cable segment's range to 14 tiles. Keep arrow direction in mind: a machine receiving power does not automatically pass it onward.

The camera flashlight is not a power consumer. Lamp Posts and Floodlights are cosmetic night-light sources and also do not consume grid power.
