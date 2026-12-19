# Factory Frontier 1.1.0 changes

- New factories start with no placed buildings and no pre-owned building inventory. The player starts with $650 and builds from the shop.
- Added a joule-based power simulation with watt-based generation and demand, cable-connected networks, per-cable transmission capacity, length-based efficiency, losses, priority dispatch, partial-power throttling, and batteries.
- Added Geothermal Power Plant (1,200 W), Solar Array (up to 520 W), and Battery Bank (3.6 MJ) catalogue entries.
- Added the GRID dashboard, live power HUD, power status markers, and electrical information in the building inspector and shop.
- Existing building types now have power requirements. Item transport and production pause or slow when machines are underpowered.
- Battery charge and cable properties are saved. Older version-2 saves still load; they may need a generator because the original buildings had no electrical supply.
- Installed all four supplied grass textures in `spr/` and the supplied soundtrack in `mus/bgm_normal.wav`.
- Added `CUSTOM_BUILDINGS_TUTORIAL.md`, `POWER_SYSTEM.md`, and updated project documentation.

The project source has been checked for delimiter/string balance, catalogue ID uniqueness, config validity, and asset integrity. The Tiny Engine runtime/compiler was not available in this workspace, so a live in-engine launch test could not be performed here.
