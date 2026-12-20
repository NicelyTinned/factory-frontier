-- Factory Frontier building catalog.
-- Ports are tile-relative and rotate with their building. Channels are "item" or "fluid".

local function conduitPorts(channel)
    return {
        { id = "west_in", role = "input", channel = channel, x = 0, y = 0, side = 2 },
        { id = "north_in", role = "input", channel = channel, x = 0, y = 0, side = 3 },
        { id = "east_in", role = "input", channel = channel, x = 0, y = 0, side = 0 },
        { id = "south_in", role = "input", channel = channel, x = 0, y = 0, side = 1 },
        { id = "west_out", role = "output", channel = channel, x = 0, y = 0, side = 2 },
        { id = "north_out", role = "output", channel = channel, x = 0, y = 0, side = 3 },
        { id = "east_out", role = "output", channel = channel, x = 0, y = 0, side = 0 },
        { id = "south_out", role = "output", channel = channel, x = 0, y = 0, side = 1 },
    }
end

local function oneOutput(id, channel, accepts)
    return {
        { id = id, role = "output", channel = channel or "item", x = 1, y = 0, side = 0, accepts = accepts },
    }
end

return {
    -- Starter-era logistics. Pipes are universal four-way conduits; the routing
    -- simulation chooses a connected exit, so bends and junctions work naturally.
    {
        id = "item_pipe", name = "Item Pipe MK1", short = "IP", cost = 5,
        color = 0x9a7658ff, desc = "Rusty item conduit. Drag to lay long runs; pipes can bend and branch.",
        category = "Logistics", size = { w = 1, h = 1 }, machine = "pipe", channel = "item", speed = 2.8,
        ports = conduitPorts("item"),
    },
    {
        id = "fluid_pipe", name = "Fluid Pipe MK1", short = "FP", cost = 7,
        color = 0x568c9bff, desc = "Carries water and other fluids. Drag to lay it and turn corners.",
        category = "Logistics", size = { w = 1, h = 1 }, machine = "pipe", channel = "fluid", speed = 2.5,
        ports = conduitPorts("fluid"),
    },
    {
        id = "coal_extractor", name = "Coal Extractor MK1", short = "COAL", cost = 95,
        texture = "spr/buildings/coal_extractor.png",
        textureRotations = {
            east = "spr/buildings/coal_extractor_east.png", south = "spr/buildings/coal_extractor_south.png",
            west = "spr/buildings/coal_extractor_west.png", north = "spr/buildings/coal_extractor_north.png",
        },
        color = 0x796c61ff, desc = "A rusty starter machine that extracts coal for selling and research.",
        category = "Production", size = { w = 3, h = 2 }, machine = "producer", interval = 2.8,
        product = "coal", productChannel = "item", power = { demandW = 38, priority = 3 },
        ports = oneOutput("coal_out", "item", { "coal" }),
    },
    {
        id = "van_depot", name = "Van Depot MK1", short = "VAN", cost = 75,
        texture = "spr/buildings/van_depot.png",
        textureRotations = {
            east = "spr/buildings/van_depot_east.png", south = "spr/buildings/van_depot_south.png",
            west = "spr/buildings/van_depot_west.png", north = "spr/buildings/van_depot_north.png",
        },
        color = 0x6e967aff, desc = "Receives goods and sells them. Your first little logistics business.",
        category = "Economy", size = { w = 3, h = 2 }, machine = "seller", power = { demandW = 8, priority = 1 },
        ports = {
            { id = "goods_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "goods_in_b", role = "input", channel = "item", x = 0, y = 1, side = 2 },
        },
    },
    {
        id = "wind_turbine", name = "Wind Turbine MK1", short = "WIND", cost = 125,
        texture = "spr/buildings/wind_turbine.png",
        textureRotations = {
            east = "spr/buildings/wind_turbine_east.png", south = "spr/buildings/wind_turbine_south.png",
            west = "spr/buildings/wind_turbine_west.png", north = "spr/buildings/wind_turbine_north.png",
        },
        color = 0x87928aff, desc = "A slightly battered wind generator. Output changes with the wind.",
        category = "Power", size = { w = 2, h = 3 }, machine = "generator",
        power = { generateW = 430, wind = true, priority = 0 }, ports = {},
    },
    {
        id = "research_center", name = "Research Center MK1", short = "R&D", cost = 135,
        texture = "spr/buildings/research_center.png",
        textureRotations = {
            east = "spr/buildings/research_center_east.png", south = "spr/buildings/research_center_south.png",
            west = "spr/buildings/research_center_west.png", north = "spr/buildings/research_center_north.png",
        },
        color = 0x7c79a1ff, desc = "Turns coal and delivered materials into Research Points.",
        category = "Research", size = { w = 3, h = 2 }, machine = "lab", power = { demandW = 28, priority = 1 },
        ports = {
            { id = "sample_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "sample_in_b", role = "input", channel = "item", x = 0, y = 1, side = 2 },
        },
    },
    {
        id = "electric_pole", name = "Electric Pole MK1", short = "POLE", cost = 16,
        texture = "spr/buildings/electric_pole.png",
        textureRotations = {
            east = "spr/buildings/electric_pole_east.png", south = "spr/buildings/electric_pole_south.png",
            west = "spr/buildings/electric_pole_west.png", north = "spr/buildings/electric_pole_north.png",
        },
        color = 0x927b5eff, desc = "Rusty distribution pole. Extends one-way wires up to 14 tiles and supports two colors.",
        category = "Power", size = { w = 1, h = 1 }, machine = "pole",
        power = { wireReach = 14, wireColors = 2, priority = 0 }, ports = {},
    },

    -- Early upgrades bought from the shop or unlocked with research.
    {
        id = "iron_extractor", name = "Iron Extractor MK1", short = "FE", cost = 115,
        texture = "spr/buildings/iron_extractor.png",
        textureRotations = {
            east = "spr/buildings/iron_extractor_east.png", south = "spr/buildings/iron_extractor_south.png",
            west = "spr/buildings/iron_extractor_west.png", north = "spr/buildings/iron_extractor_north.png",
        },
        color = 0x788c77ff, desc = "Extracts iron ore for smelting into metal plates.",
        category = "Production", tech = "metalworks", size = { w = 3, h = 2 }, machine = "producer",
        interval = 3.1, product = "ore", productChannel = "item", power = { demandW = 46, priority = 3 },
        ports = oneOutput("ore_out", "item", { "ore" }),
    },
    {
        id = "smelter", name = "Smelter MK1", short = "SM", cost = 155,
        texture = "spr/buildings/smelter.png",
        textureRotations = {
            east = "spr/buildings/smelter_east.png", south = "spr/buildings/smelter_south.png",
            west = "spr/buildings/smelter_west.png", north = "spr/buildings/smelter_north.png",
        },
        color = 0xb46b42ff, desc = "Smelts iron ore into metal plates.",
        category = "Production", tech = "metalworks", size = { w = 2, h = 1 }, machine = "recipe", power = { demandW = 95, priority = 2 },
        recipe = { inputs = { ore = 1 }, outputs = { { item = "plate", count = 1, port = "plate_out" } }, seconds = 0.95 },
        ports = {
            { id = "ore_in", role = "input", channel = "item", x = 0, y = 0, side = 2, accepts = { "ore" } },
            { id = "plate_out", role = "output", channel = "item", x = 1, y = 0, side = 0, accepts = { "plate" } },
        },
    },
    {
        id = "water_pump", name = "Water Pump MK1", short = "H2O", cost = 95,
        texture = "spr/buildings/water_pump.png",
        textureRotations = {
            east = "spr/buildings/water_pump_east.png", south = "spr/buildings/water_pump_south.png",
            west = "spr/buildings/water_pump_west.png", north = "spr/buildings/water_pump_north.png",
        },
        color = 0x588e9cff, desc = "Pumps water into fluid pipes. Requires Waterworks research.",
        category = "Fluids", tech = "waterworks", size = { w = 2, h = 1 }, machine = "producer",
        interval = 2.0, product = "water", productChannel = "fluid", power = { demandW = 42, priority = 2 },
        ports = oneOutput("water_out", "fluid", { "water" }),
    },
    {
        id = "water_tank", name = "Water Tank MK1", short = "TANK", cost = 85,
        texture = "spr/buildings/water_tank.png",
        textureRotations = {
            east = "spr/buildings/water_tank_east.png", south = "spr/buildings/water_tank_south.png",
            west = "spr/buildings/water_tank_west.png", north = "spr/buildings/water_tank_north.png",
        },
        color = 0x4c8294ff, desc = "Stores fluid delivered through a fluid pipe.",
        category = "Fluids", tech = "waterworks", size = { w = 1, h = 2 }, machine = "fluid_tank", fluidCapacity = 240,
        ports = {
            { id = "fluid_in", role = "input", channel = "fluid", x = 0, y = 0, side = 2 },
            { id = "fluid_in_b", role = "input", channel = "fluid", x = 0, y = 1, side = 2 },
        },
    },
    {
        id = "lamp_post", name = "Lamp Post", short = "LAMP", cost = 25,
        texture = "spr/buildings/lamp_post.png",
        textureRotations = {
            east = "spr/buildings/lamp_post_east.png", south = "spr/buildings/lamp_post_south.png",
            west = "spr/buildings/lamp_post_west.png", north = "spr/buildings/lamp_post_north.png",
        },
        color = 0xc1a66cff, desc = "Cosmetic warm light that brightens the surrounding area at night.",
        category = "Lighting", size = { w = 1, h = 1 }, machine = "light", lightRadius = 5, lightColor = 0xffd18aff, ports = {},
    },
    {
        id = "floodlight", name = "Floodlight", short = "FLOOD", cost = 65,
        texture = "spr/buildings/floodlight.png",
        textureRotations = {
            east = "spr/buildings/floodlight_east.png", south = "spr/buildings/floodlight_south.png",
            west = "spr/buildings/floodlight_west.png", north = "spr/buildings/floodlight_north.png",
        },
        color = 0xaaa58aff, desc = "A brighter cosmetic area light with a wider radius.",
        category = "Lighting", size = { w = 1, h = 1 }, machine = "light", lightRadius = 9, lightColor = 0xc9e7ffff, ports = {},
    },

    -- Research progression.
    {
        id = "assembler", name = "Assembler", short = "AS", cost = 280,
        texture = "spr/buildings/assembler.png",
        textureRotations = {
            east = "spr/buildings/assembler_east.png", south = "spr/buildings/assembler_south.png",
            west = "spr/buildings/assembler_west.png", north = "spr/buildings/assembler_north.png",
        },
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
        id = "splitter", name = "Splitter", short = "SP", cost = 190,
        texture = "spr/buildings/splitter.png",
        textureRotations = {
            east = "spr/buildings/splitter_east.png", south = "spr/buildings/splitter_south.png",
            west = "spr/buildings/splitter_west.png", north = "spr/buildings/splitter_north.png",
        },
        color = 0x9b8a45ff, desc = "Sends items across connected outputs in round-robin order.",
        category = "Logistics", tech = "automation", size = { w = 1, h = 1 }, machine = "splitter", speed = 2.2, power = { demandW = 14, priority = 2 },
        ports = {
            { id = "item_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "east_out", role = "output", channel = "item", x = 0, y = 0, side = 0 },
            { id = "south_out", role = "output", channel = "item", x = 0, y = 0, side = 1 },
        },
    },
    {
        id = "foundry", name = "Foundry", short = "FD", cost = 390,
        texture = "spr/buildings/foundry.png",
        textureRotations = {
            east = "spr/buildings/foundry_east.png", south = "spr/buildings/foundry_south.png",
            west = "spr/buildings/foundry_west.png", north = "spr/buildings/foundry_north.png",
        },
        color = 0x9d583cff, desc = "A 3x3 furnace with two ore inlets and plate/slag outlets.",
        category = "Production", tech = "foundry_tech", size = { w = 3, h = 3 }, machine = "recipe", power = { demandW = 240, priority = 3 },
        recipe = {
            inputs = { ore = 2 },
            outputs = { { item = "plate", count = 1, port = "plate_out" }, { item = "slag", count = 1, port = "slag_out" } },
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
        textureRotations = {
            east = "spr/buildings/assembly_plant_east.png", south = "spr/buildings/assembly_plant_south.png",
            west = "spr/buildings/assembly_plant_west.png", north = "spr/buildings/assembly_plant_north.png",
        },
        color = 0x477f9fff, desc = "A 4x3 plant with two plate inputs and one gear output.",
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
        textureRotations = {
            east = "spr/buildings/sorting_hub_east.png", south = "spr/buildings/sorting_hub_south.png",
            west = "spr/buildings/sorting_hub_west.png", north = "spr/buildings/sorting_hub_north.png",
        },
        color = 0x897d49ff, desc = "Sorts ore, plates, gears and slag into filtered output lines.",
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

    -- Legacy definitions remain loadable for old saves, but are no longer sold.
    {
        id = "conveyor", name = "Legacy Conveyor", short = ">>", cost = 8, hidden = true,
        texture = "spr/buildings/conveyor.png", color = 0x66818aff, desc = "Old belt retained for save migration.",
        category = "Legacy", size = { w = 1, h = 1 }, machine = "belt", speed = 2.3, power = { demandW = 8, priority = 2 },
        ports = {
            { id = "item_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "item_out", role = "output", channel = "item", x = 0, y = 0, side = 0 },
        },
    },
    {
        id = "fast_belt", name = "Legacy Turbo Belt", short = ">>>", cost = 24, hidden = true,
        texture = "spr/buildings/fast_belt.png", color = 0x4c9eaeff, desc = "Old belt retained for save migration.",
        category = "Legacy", size = { w = 1, h = 1 }, machine = "belt", speed = 3.8, power = { demandW = 16, priority = 2 },
        ports = {
            { id = "item_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "item_out", role = "output", channel = "item", x = 0, y = 0, side = 0 },
        },
    },
    {
        id = "pipe", name = "Legacy Item Pipe", short = "P", cost = 5, hidden = true,
        texture = "spr/buildings/pipe.png", color = 0x77918aff, desc = "Old pipe retained for save migration.",
        category = "Legacy", size = { w = 1, h = 1 }, machine = "pipe", speed = 2.1,
        ports = conduitPorts("item"),
    },
    {
        id = "extractor", name = "Legacy Extractor", short = "EX", cost = 95, hidden = true,
        texture = "spr/buildings/extractor.png", color = 0x688a5aff, desc = "Old ore extractor retained for save migration.",
        category = "Legacy", size = { w = 2, h = 2 }, machine = "producer", interval = 2.7, product = "ore",
        power = { demandW = 45, priority = 3 }, ports = oneOutput("ore_out", "item", { "ore" }),
    },
    {
        id = "seller", name = "Legacy Market Dock", short = "$", cost = 70, hidden = true,
        texture = "spr/buildings/seller.png", color = 0x4f967aff, desc = "Old seller retained for save migration.",
        category = "Legacy", size = { w = 2, h = 2 }, machine = "seller", power = { demandW = 15, priority = 1 },
        ports = {
            { id = "goods_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "goods_in_b", role = "input", channel = "item", x = 0, y = 1, side = 2 },
        },
    },
    {
        id = "lab", name = "Legacy Research Lab", short = "RP", cost = 165, hidden = true,
        texture = "spr/buildings/lab.png", color = 0x7869a5ff, desc = "Old research lab retained for save migration.",
        category = "Legacy", size = { w = 2, h = 2 }, machine = "lab", power = { demandW = 60, priority = 1 },
        ports = {
            { id = "sample_in", role = "input", channel = "item", x = 0, y = 0, side = 2 },
            { id = "sample_in_b", role = "input", channel = "item", x = 0, y = 1, side = 2 },
        },
    },
    {
        id = "geothermal_plant", name = "Legacy Geothermal Plant", short = "TP", cost = 170, hidden = true,
        texture = "spr/buildings/geothermal_plant.png", color = 0xc16e43ff, desc = "Legacy generator retained for old saves.",
        category = "Legacy", size = { w = 3, h = 3 }, machine = "generator",
        power = { generateW = 1200, priority = 0 }, ports = {},
    },
    {
        id = "solar_array", name = "Legacy Solar Array", short = "PV", cost = 125, hidden = true,
        texture = "spr/buildings/solar_array.png", color = 0xd6b65fff, desc = "Legacy generator retained for old saves.",
        category = "Legacy", size = { w = 4, h = 3 }, machine = "solar",
        power = { generateW = 520, solar = true, priority = 0 }, ports = {},
    },
    {
        id = "battery_bank", name = "Legacy Battery Bank", short = "BAT", cost = 105, hidden = true,
        texture = "spr/buildings/battery_bank.png", color = 0x4c9b91ff, desc = "Legacy battery retained for old saves.",
        category = "Legacy", size = { w = 3, h = 2 }, machine = "battery", gauge = { x = 9, y = 11, w = 30, h = 10 },
        power = { storageJ = 3600000, maxChargeW = 500, maxDischargeW = 700, roundTripEfficiency = 0.92, priority = 0 }, ports = {},
    },
}
