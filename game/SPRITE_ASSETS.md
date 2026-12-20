# Pixel-art sprite pipeline

`tools/generate_sprites.py` uses Pillow to generate the game's hand-authored-at-pixel-scale sprite families.

- `spr/buildings/`: twenty-six building designs with east/south/west/north facings. Image dimensions match the building's tile footprint (16 pixels per tile).
- `spr/pipes/`: sixteen connection masks for each material channel. The mask bits are east, south, west and north, in that order. The MKII building designs use brighter alloy/insulation accents; the thermal machines have dedicated well, heater, boiler-vessel and turbine/condenser silhouettes.
- Night lighting is computed in world space and applied directly to terrain/building sprite tint values; no full-screen or radial light overlays are used.

Regenerate the artwork with:

```bash
python3 tools/generate_sprites.py
```

Requires Pillow. The generator overwrites only the generated building and pipe PNGs.
