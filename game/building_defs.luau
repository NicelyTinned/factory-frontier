-- Building catalog for Factory Frontier.
--
-- Port schema:
--   id       unique port name inside this building definition
--   role     "input" or "output"
--   channel  "item" (additional channels can be added to the renderer later)
--   x, y     tile offset from the building's unrotated top-left corner
--   side     0=east, 1=south, 2=west, 3=north
--   accepts  optional item-kind whitelist; omitted means every item kind
--
-- Footprints are measured in map tiles. The runtime rotates footprints and
-- ports together, so these coordinates are always authored at rotation 0.

return {
    {
        id = "extractor", name = "Extractor", short = "EX", cost = 95,
        texture = "spr/buildings/extractor.png",
        textureRotations = { east = "spr/buildings/extractor.png", south = "spr/buildings/extractor_south.png", west = "spr/buildings/extractor_west.png", north = "spr/buildings/extractor_north.png" },
        color = 0x688a5aff, desc = "Extracts raw ore through its output port.",
        category = "Production", size = { w = 2, h = 2 }, machine = "producer",
        interval = 2.7, product = "ore", power = { demandW = 45, priority = 3 },
        ports = {
            { id = "ore_out", role = "output", channel = "item", x = 1, y = 0, side = 0, accepts = { "ore" } },
        },
    },
    {
        id = "conveyor", name = "Conveyor", short = ">>", cost = 8,
        texture = "spr/buildings/conveyor.png",
        textureRotations = { east = "spr/buildings/conveyor.png", south = "spr/buildings/conveyor_south.png", west = "spr/buildings/conveyor_west.png", north = "spr/buildings/conveyor_north.png" },
        color = 0x66818aff, desc = "Moves items from its west input to its east output.",
        category = "Logistics", size = { w = 1, h = 1 }, machine = "belt", speed = 2.3, power = { demandW = 8, priority = 2 },
        ports = {
            { id = "item_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "item_out", role = "output", channel = "item", x = 0, y = 0, side = 0 },
        },
    },
    {
        id = "seller", name = "Market Dock", short = "$", cost = 70,
        texture = "spr/buildings/seller.png",
        textureRotations = { east = "spr/buildings/seller.png", south = "spr/buildings/seller_south.png", west = "spr/buildings/seller_west.png", north = "spr/buildings/seller_north.png" },
        color = 0x4f967aff, desc = "Accepts delivered goods and sells them for Money.",
        category = "Economy", size = { w = 2, h = 2 }, machine = "seller", power = { demandW = 15, priority = 1 },
        ports = {
            { id = "goods_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "goods_in_b", role = "input", channel = "item", x = 0, y = 1, side = 2 },
        },
    },
    {
        id = "lab", name = "Research Lab", short = "RP", cost = 165,
        texture = "spr/buildings/lab.png",
        textureRotations = { east = "spr/buildings/lab.png", south = "spr/buildings/lab_south.png", west = "spr/buildings/lab_west.png", north = "spr/buildings/lab_north.png" },
        color = 0x7869a5ff, desc = "Consumes incoming goods and generates Research Points.",
        category = "Research", size = { w = 2, h = 2 }, machine = "lab", power = { demandW = 60, priority = 1 },
        ports = {
            { id = "sample_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "sample_in_b", role = "input", channel = "item", x = 0, y = 1, side = 2 },
        },
    },
    {
        id = "smelter", name = "Smelter", short = "SM", cost = 140,
        texture = "spr/buildings/smelter.png",
        textureRotations = { east = "spr/buildings/smelter.png", south = "spr/buildings/smelter_south.png", west = "spr/buildings/smelter_west.png", north = "spr/buildings/smelter_north.png" },
        color = 0xb46b42ff, desc = "Smelts one ore into one metal plate.",
        category = "Production", tech = "metalworks", size = { w = 2, h = 2 }, machine = "recipe", power = { demandW = 120, priority = 2 },
        recipe = { inputs = { ore = 1 }, outputs = { { item = "plate", count = 1, port = "plate_out" } }, seconds = 0.72 },
        ports = {
            { id = "ore_in", role = "input", channel = "item", x = 0, y = 0, side = 2, accepts = { "ore" } },
            { id = "plate_out", role = "output", channel = "item", x = 1, y = 0, side = 0, accepts = { "plate" } },
        },
    },
    {
        id = "assembler", name = "Assembler", short = "AS", cost = 280,
        texture = "spr/buildings/assembler.png",
        textureRotations = { east = "spr/buildings/assembler.png", south = "spr/buildings/assembler_south.png", west = "spr/buildings/assembler_west.png", north = "spr/buildings/assembler_north.png" },
        color = 0x5483a8ff, desc = "Combines two plates into one precision gear.",
        category = "Production", tech = "assembly", size = { w = 3, h = 2 }, machine = "recipe", power = { demandW = 180, priority = 2 },
        recipe = { inputs = { plate = 2 }, outputs = { { item = "gear", count = 1, port = "gear_out" } }, seconds = 1.25 },
        ports = {
            { id = "plate_in", role = "input", channel = "item", x = 0, y = 0, side = 2, accepts = { "plate" } },
            { id = "plate_in_b", role = "input", channel = "item", x = 0, y = 1, side = 2, accepts = { "plate" } },
            { id = "gear_out", role = "output", channel = "item", x = 2, y = 0, side = 0, accepts = { "gear" } },
        },
    },
    {
        id = "fast_belt", name = "Turbo Belt", short = ">>>", cost = 24,
        texture = "spr/buildings/fast_belt.png",
        textureRotations = { east = "spr/buildings/fast_belt.png", south = "spr/buildings/fast_belt_south.png", west = "spr/buildings/fast_belt_west.png", north = "spr/buildings/fast_belt_north.png" },
        color = 0x4c9eaeff, desc = "A faster conveyor for busy production lines.",
        category = "Logistics", tech = "fast_logistics", size = { w = 1, h = 1 }, machine = "belt", speed = 3.8, power = { demandW = 16, priority = 2 },
        ports = {
            { id = "item_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "item_out", role = "output", channel = "item", x = 0, y = 0, side = 0 },
        },
    },
    {
        id = "splitter", name = "Splitter", short = "SP", cost = 190,
        texture = "spr/buildings/splitter.png",
        textureRotations = { east = "spr/buildings/splitter.png", south = "spr/buildings/splitter_south.png", west = "spr/buildings/splitter_west.png", north = "spr/buildings/splitter_north.png" },
        color = 0x9b8a45ff, desc = "Alternates items across two independently connected outputs.",
        category = "Logistics", tech = "automation", size = { w = 1, h = 1 }, machine = "splitter", speed = 2.2, power = { demandW = 14, priority = 2 },
        ports = {
            { id = "item_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "east_out", role = "output", channel = "item", x = 0, y = 0, side = 0 },
            { id = "south_out", role = "output", channel = "item", x = 0, y = 0, side = 1 },
        },
    },
    {
        id = "pipe", name = "Item Pipe", short = "P", cost = 5,
        texture = "spr/buildings/pipe.png",
        color = 0x77918aff, desc = "A four-way item conduit. Items continue straight through.",
        category = "Logistics", size = { w = 1, h = 1 }, machine = "pipe", speed = 2.1, power = { demandW = 5, priority = 2 },
        ports = {
            { id = "west_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "north_in", role = "input", channel = "item", x = 0, y = 0, side = 3 },
            { id = "east_in", role = "input", channel = "item", x = 0, y = 0, side = 0 },
            { id = "south_in", role = "input", channel = "item", x = 0, y = 0, side = 1 },
            { id = "west_out", role = "output", channel = "item", x = 0, y = 0, side = 2 },
            { id = "north_out", role = "output", channel = "item", x = 0, y = 0, side = 3 },
            { id = "east_out", role = "output", channel = "item", x = 0, y = 0, side = 0 },
            { id = "south_out", role = "output", channel = "item", x = 0, y = 0, side = 1 },
        },
    },
    {
        id = "foundry", name = "Foundry", short = "FD", cost = 390,
        texture = "spr/buildings/foundry.png",
        textureRotations = { east = "spr/buildings/foundry.png", south = "spr/buildings/foundry_south.png", west = "spr/buildings/foundry_west.png", north = "spr/buildings/foundry_north.png" },
        color = 0x9d583cff, desc = "A 3x3 furnace with two ore inlets and two item outlets.",
        category = "Production", tech = "foundry_tech", size = { w = 3, h = 3 }, machine = "recipe", power = { demandW = 240, priority = 3 },
        recipe = {
            inputs = { ore = 2 },
            outputs = {
                { item = "plate", count = 1, port = "plate_out" },
                { item = "slag", count = 1, port = "slag_out" },
            },
            seconds = 1.45,
        },
        ports = {
            { id = "ore_in_top", role = "input", channel = "item", x = 0, y = 0, side = 2, accepts = { "ore" } },
            { id = "ore_in_bottom", role = "input", channel = "item", x = 0, y = 2, side = 2, accepts = { "ore" } },
            { id = "plate_out", role = "output", channel = "item", x = 2, y = 0, side = 0, accepts = { "plate" } },
            { id = "slag_out", role = "output", channel = "item", x = 2, y = 2, side = 0, accepts = { "slag" } },
        },
    },
    {
        id = "assembly_plant", name = "Assembly Plant", short = "AP", cost = 520,
        texture = "spr/buildings/assembly_plant.png",
        textureRotations = { east = "spr/buildings/assembly_plant.png", south = "spr/buildings/assembly_plant_south.png", west = "spr/buildings/assembly_plant_west.png", north = "spr/buildings/assembly_plant_north.png" },
        color = 0x477f9fff, desc = "A 4x3 plant with two separate plate inputs and one gear output.",
        category = "Production", tech = "assembly_plant_tech", size = { w = 4, h = 3 }, machine = "recipe", power = { demandW = 320, priority = 3 },
        recipe = { inputs = { plate = 2 }, outputs = { { item = "gear", count = 1, port = "gear_out" } }, seconds = 0.82 },
        ports = {
            { id = "plate_in_top", role = "input", channel = "item", x = 0, y = 0, side = 2, accepts = { "plate" } },
            { id = "plate_in_bottom", role = "input", channel = "item", x = 0, y = 2, side = 2, accepts = { "plate" } },
            { id = "gear_out", role = "output", channel = "item", x = 3, y = 1, side = 0, accepts = { "gear" } },
        },
    },
    {
        id = "sorting_hub", name = "Sorting Hub", short = "SORT", cost = 460,
        texture = "spr/buildings/sorting_hub.png",
        textureRotations = { east = "spr/buildings/sorting_hub.png", south = "spr/buildings/sorting_hub_south.png", west = "spr/buildings/sorting_hub_west.png", north = "spr/buildings/sorting_hub_north.png" },
        color = 0x897d49ff, desc = "A 3x4 router: accepts items on the west and sorts by item type to the east.",
        category = "Logistics", tech = "sorting_hub_tech", size = { w = 3, h = 4 }, machine = "router", power = { demandW = 38, priority = 2 },
        ports = {
            { id = "in_ore", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "in_plate", role = "input", channel = "item", x = 0, y = 1, side = 2 },
            { id = "in_gear", role = "input", channel = "item", x = 0, y = 2, side = 2 },
            { id = "in_slag", role = "input", channel = "item", x = 0, y = 3, side = 2 },
            { id = "out_ore", role = "output", channel = "item", x = 2, y = 0, side = 0, accepts = { "ore" } },
            { id = "out_plate", role = "output", channel = "item", x = 2, y = 1, side = 0, accepts = { "plate" } },
            { id = "out_gear", role = "output", channel = "item", x = 2, y = 2, side = 0, accepts = { "gear" } },
            { id = "out_slag", role = "output", channel = "item", x = 2, y = 3, side = 0, accepts = { "slag" } },
        },
    },
    {
        id = "geothermal_plant", name = "Geothermal Power Plant", short = "TP", cost = 170,
        texture = "spr/buildings/geothermal_plant.png",
        color = 0xc16e43ff, desc = "A steady 1.2 kW grid source for the early factory.",
        category = "Power", size = { w = 3, h = 3 }, machine = "generator",
        power = { generateW = 1200, priority = 0 },
        ports = {},
    },
    {
        id = "solar_array", name = "Solar Array", short = "PV", cost = 125,
        texture = "spr/buildings/solar_array.png",
        color = 0xd6b65fff, desc = "Produces clean power that rises and falls with the daylight cycle.",
        category = "Power", size = { w = 4, h = 3 }, machine = "solar",
        power = { generateW = 520, solar = true, priority = 0 },
        ports = {},
    },
    {
        id = "battery_bank", name = "Battery Bank", short = "BAT", cost = 105,
        texture = "spr/buildings/battery_bank.png",
        color = 0x4c9b91ff, desc = "Stores 3.6 MJ and balances demand peaks or solar downtime.",
        category = "Power", size = { w = 3, h = 2 }, machine = "battery", gauge = { x = 9, y = 11, w = 30, h = 10 },
        power = { storageJ = 3600000, maxChargeW = 500, maxDischargeW = 700, roundTripEfficiency = 0.92, priority = 0 },
        ports = {},
    },

}
