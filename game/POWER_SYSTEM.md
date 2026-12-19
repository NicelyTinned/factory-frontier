# Electrical grid reference

## Core units

- `generateW`: generator output in watts (J/s).
- `demandW`: machine demand in watts.
- `energyJ`: battery state of charge in joules.
- `storageJ`: maximum battery capacity in joules.
- `maxChargeW` / `maxDischargeW`: battery power limits in watts.

For a constant power level, energy is `watts * seconds`. The simulation uses seconds from the frame delta, so stored energy changes smoothly rather than in whole-second jumps.

## Add electricity to a building

A consumer can add this field to any existing building definition:

```lua
power = {
    demandW = 90,
    priority = 2,
}
```

A generator uses:

```lua
power = {
    generateW = 600,
}
```

A solar generator uses the same output field plus `solar = true`; its output is multiplied by the current daylight factor:

```lua
power = {
    generateW = 520,
    solar = true,
}
```

A battery uses:

```lua
power = {
    storageJ = 3600000,
    maxChargeW = 500,
    maxDischargeW = 700,
    roundTripEfficiency = 0.92,
}
```

`roundTripEfficiency` is split between charging and discharging. A 0.92 setting therefore stores and later returns roughly 92% of the energy that passes through a complete cycle.

## Grid connection rules

The existing **WIRE** tool creates power-grid links between two buildings. A cable can connect buildings up to 24 tiles apart. New links use `maxW = 1800`. Efficiency is calculated from Manhattan cable length with `clamp(0.995 - distance * 0.0004, 0.90, 0.995)`, so long runs have slightly larger transmission losses. Version-2 saves without cable properties are loaded with 1,800 W capacity and 98.5% efficiency.

Buildings connected by one or more wires form a network. Item movement still uses the separate spatial item-port system. A WIRE link does not connect item ports, and item ports do not carry electricity.

The allocator:

1. Finds connected components in the building/cable graph.
2. Totals available generator output, machine demand and battery capability.
3. Applies average cable efficiency and aggregate cable capacity.
4. Supplies consumers in descending `power.priority` order.
5. Slows machines according to `powerRatio`, from 0 (blackout) to 1 (full supply).
6. Discharges batteries for shortages and charges them with unused generation.
7. Reports delivered power, stored energy, estimated losses and outages to the GRID screen.

Priority guidance: 3 for critical production, 2 for normal logistics/production, and 1 for optional systems. Equal-priority machines are allocated in building-ID order for deterministic behavior.

## Extending the simulation

The allocator is `allocatePower(dt)` in `main.luau`. `powerOutputFor(building, dt)` calculates variable generation. The grid dashboard is `drawPowerDashboard()`. Power properties are read from the building catalogue, so most new electrical buildings need no custom simulation code.

For more detailed electrical engineering, extend the allocator with per-edge current flow, separate voltage tiers, transformer conversion, fuse trips, or fuel-backed generators. The current system uses connected components and aggregate cable capacity; it does not yet solve a full nodal voltage/current network.
