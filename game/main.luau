-- Factory Frontier
-- A touch-friendly factory sandbox built entirely inside game/.
-- The map is a 1000 x 1000 grass-tile grid. Items and fluids move through
-- channel-matched pipes; only Money and Research Points are currencies.

local Json = require("@engine/json")
local Audio = require("@engine/audio")
local BUILDINGS = require("building_defs")

-- Grass textures are 16x16, so one world tile is exactly 16x16 pixels.
local TILE = 16
local MAP_W, MAP_H = 1000, 1000
local WORLD_W, WORLD_H = MAP_W * TILE, MAP_H * TILE
local W, H = gfx.size()
local screen = "menu"
local returnScreen = "game"
local savePurpose = "load"
local toast = { text = "", time = 0 }
local clock = 0

local camera = { x = WORLD_W * 0.5, y = WORLD_H * 0.5, zoom = 1 }
local grass = {}
local buildingTextures = {}
local cloudLayers = {}
local decorImages = {}
local sounds = {}
local bgm = nil

local buildings = {}
local buildingAt = {}
local items = {}
local wires = {}
local powerNetworks = {}
local powerSummary = { generationW = 0, demandW = 0, servedW = 0, storedJ = 0, lossW = 0, networks = 0 }
local inventory = {}
local unlocked = {}
local money = 420
local rp = 0
local nextBuildingId = 1
local selectedBuilding = nil
local selectedBuild = "item_pipe"
local buildRotation = 0
local buildInventoryPage = 1
local currentTool = "build"
local wireStart = nil
local wireColorIndex = 1
local flashlightEnabled = true
local moveBuildingId = nil
local selectedSave = 1
local savePage = 1
local saveName = "My Factory"
local nameKeyboard = false
local slots = {}
local autosaveTimer = 0
local pinchDistance = nil
local pinchCenter = nil
local pointers = {}
local gesture = nil
local uiButtons = {}
local uiBlockers = {}
local UI = { s = 1, w = 960, h = 540 } -- virtual UI canvas (see computeUI)
local shopPage, researchPage = 1, 1
local pendingPlace = nil -- { tx, ty }: tile the player tapped while previewing a placement
local quickPlace = false -- true = a single tap places immediately
local shiftFlip = false
local delHold = nil
local powerWarnCooldown = 0
local wasBrownout = false
local game = {}

local TECH = {
    { id = "metalworks", name = "Metalworks", tier = 1, cost = 20, desc = "Unlocks iron extraction and the smelter for turning ore into plates.", unlocks = "smelter" },
    { id = "waterworks", name = "Waterworks", tier = 1, cost = 16, desc = "Unlocks water pumps and fluid storage.", unlocks = "water_pump" },
    { id = "assembly", name = "Mechanical Assembly", tier = 2, cost = 58, requires = "metalworks", desc = "Unlocks the Assembler and gear production.", unlocks = "assembler" },
    { id = "automation", name = "Smart Routing", tier = 2, cost = 86, requires = "assembly", desc = "Unlocks splitters for branching factory lines.", unlocks = "splitter" },
    { id = "foundry_tech", name = "Heavy Foundry", tier = 2, cost = 105, requires = "metalworks", desc = "Unlocks a multi-port foundry for plates and slag.", unlocks = "foundry" },
    { id = "assembly_plant_tech", name = "Industrial Assembly", tier = 3, cost = 155, requires = "assembly", desc = "Unlocks a larger plant with separate plate inlets.", unlocks = "assembly_plant" },
    { id = "sorting_hub_tech", name = "Item Routing Matrix", tier = 3, cost = 125, requires = "automation", desc = "Unlocks a router with four filtered output lines.", unlocks = "sorting_hub" },
    { id = "advanced_industry", name = "Advanced Industry", tier = 2, cost = 125, requiresAll = { "metalworks", "assembly" },
        desc = "Unlocks MKII miners, a faster smelter, alloy pipes, a stronger wind turbine and longer-range poles.",
        unlocks = { "coal_extractor_mk2", "iron_extractor_mk2", "smelter_mk2", "item_pipe_mk2", "fluid_pipe_mk2", "wind_turbine_mk2", "electric_pole_mk2" } },
    { id = "thermal_engineering", name = "Thermal Engineering", tier = 2, cost = 165, requiresAll = { "waterworks", "advanced_industry" },
        desc = "Unlocks well extraction, a startup water heater, the boiler and an insulated high-capacity tank.",
        unlocks = { "water_extractor", "water_heater", "boiler", "water_tank_mk2" } },
    { id = "steam_power", name = "Steam Power", tier = 2, cost = 225, requires = "thermal_engineering",
        desc = "Unlocks a steam turbine that generates power and returns hot condensate to the boiler loop.",
        unlocks = { "steam_turbine" } },
}

local THERMAL = { ambientTempC = 20, fluidDecayRate = 0.0018 } -- temperature helpers and tuning

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

THERMAL.defaultTemperature = function(kind)
    if kind == "steam" then return 125 end
    if kind == "hot_water" then return 82 end
    if kind == "cold_water" or kind == "water" then return 16 end
    return THERMAL.ambientTempC
end

THERMAL.temperature = function(item)
    return tonumber(item and item.temperatureC) or THERMAL.defaultTemperature(item and item.kind)
end

THERMAL.decay = function(value, dt, insulation)
    local retention = math.exp(-THERMAL.fluidDecayRate * (1 - clamp(insulation or 0, 0, 0.9)) * dt)
    return THERMAL.ambientTempC + (value - THERMAL.ambientTempC) * retention
end

local function removeItem(item)
    for index = #items, 1, -1 do
        if items[index] == item then
            table.remove(items, index)
            return
        end
    end
end

local function def(id)
    for _, d in ipairs(BUILDINGS) do
        if d.id == id then return d end
    end
    for _, d in ipairs(BUILDINGS) do
        if d.id == "item_pipe" then return d end
    end
    return BUILDINGS[1]
end

-- Building textures use one default image plus optional pre-rotated variants.
-- gfx.sprite scales images to the requested footprint; it does not rotate them.
local BUILDING_FACINGS = { "east", "south", "west", "north" }

local function getBuildingTexture(id, direction)
    local textures = buildingTextures[id]
    if not textures then return nil end
    local facing = BUILDING_FACINGS[((direction or 0) % 4) + 1]
    return textures[facing] or textures.default
end

local function sfx(name, opts)
    local sound = sounds[name]
    if not sound then return end
    opts = opts or {}
    pcall(function()
        sound:play({ volume = opts.volume or 0.5, pitch = opts.pitch or 1, bus = opts.bus or "sfx" })
    end)
end

-- kind: nil = soft click, "error" = refusal buzz, "quiet" = caller plays its own sound.
local function say(message, kind)
    toast.text = message
    toast.time = 2.6
    if kind == "error" then
        sfx("error", { volume = 0.34, bus = "ui" })
    elseif kind ~= "quiet" then
        sfx("ui_click", { volume = 0.28, pitch = 0.92 + math.random() * 0.16, bus = "ui" })
    end
end

local function loadImage(path)
    local ok, result = pcall(gfx.image, path, "nearest")
    if ok then return result end
    log.warn("asset unavailable: " .. path .. " (using procedural fallback)")
    return nil
end

local function loadSound(path)
    local ok, result = pcall(Audio.load, path)
    if ok then return result end
    return nil
end

local function keyFor(gx, gy)
    return tostring(gx) .. ":" .. tostring(gy)
end

-- Cardinal directions are shared by building rotation and item routing:
-- 0=east, 1=south, 2=west, 3=north.
local function directionDelta(dir)
    if dir == 1 then return 0, 1 end
    if dir == 2 then return -1, 0 end
    if dir == 3 then return 0, -1 end
    return 1, 0
end

local function footprintSize(id, direction)
    local size = def(id).size or { w = 1, h = 1 }
    local w, h = size.w or 1, size.h or 1
    if (direction or 0) % 2 == 1 then return h, w end
    return w, h
end

local function rotateTileOffset(x, y, width, height, direction)
    direction = (direction or 0) % 4
    if direction == 1 then return height - 1 - y, x end
    if direction == 2 then return width - 1 - x, height - 1 - y end
    if direction == 3 then return y, width - 1 - x end
    return x, y
end

local function orientedPort(building, sourcePort)
    local size = def(building.type).size or { w = 1, h = 1 }
    local ox, oy = rotateTileOffset(sourcePort.x or 0, sourcePort.y or 0, size.w or 1, size.h or 1, building.dir)
    return {
        id = sourcePort.id,
        role = sourcePort.role,
        channel = sourcePort.channel or "item",
        accepts = sourcePort.accepts,
        gx = building.gx + ox,
        gy = building.gy + oy,
        side = ((sourcePort.side or 0) + (building.dir or 0)) % 4,
        source = sourcePort,
    }
end

local function portAccepts(port, itemKind)
    if not port.accepts then return true end
    for _, accepted in ipairs(port.accepts) do
        if accepted == itemKind then return true end
    end
    return false
end

local function rebuildLookup()
    buildingAt = {}
    for _, b in ipairs(buildings) do
        local width, height = footprintSize(b.type, b.dir)
        for oy = 0, height - 1 do
            for ox = 0, width - 1 do
                buildingAt[keyFor(b.gx + ox, b.gy + oy)] = b
            end
        end
    end
end

local function atTile(gx, gy)
    return buildingAt[keyFor(gx, gy)]
end

local function tileInside(gx, gy)
    return gx >= 0 and gy >= 0 and gx < MAP_W and gy < MAP_H
end

local function canPlaceBuilding(id, gx, gy, direction, ignoreId)
    local width, height = footprintSize(id, direction)
    for oy = 0, height - 1 do
        for ox = 0, width - 1 do
            local tx, ty = gx + ox, gy + oy
            if not tileInside(tx, ty) then return false, "outside map" end
            local occupant = atTile(tx, ty)
            if occupant and occupant.id ~= ignoreId then return false, "occupied" end
        end
    end
    return true
end

local function portAt(building, gx, gy, role, side, itemKind, channel)
    channel = channel or "item"
    for _, sourcePort in ipairs(def(building.type).ports or {}) do
        if sourcePort.role == role and (sourcePort.channel or "item") == channel then
            local port = orientedPort(building, sourcePort)
            if port.gx == gx and port.gy == gy and (side == nil or port.side == side) and (itemKind == nil or portAccepts(port, itemKind)) then
                return port
            end
        end
    end
    return nil
end

local function portCount(definition, role)
    local count = 0
    for _, port in ipairs(definition.ports or {}) do
        if port.role == role then count += 1 end
    end
    return count
end

local function sizeLabel(definition, direction)
    local size = definition.size or { w = 1, h = 1 }
    local w, h = size.w or 1, size.h or 1
    if (direction or 0) % 2 == 1 then w, h = h, w end
    return tostring(w) .. "x" .. tostring(h)
end

local function clampCamera()
    local halfW, halfH = W / (2 * camera.zoom), H / (2 * camera.zoom)
    camera.x = clamp(camera.x, math.min(halfW, WORLD_W * 0.5), math.max(WORLD_W - halfW, WORLD_W * 0.5))
    camera.y = clamp(camera.y, math.min(halfH, WORLD_H * 0.5), math.max(WORLD_H - halfH, WORLD_H * 0.5))
end

local function worldPoint(sx, sy)
    return camera.x + (sx - W * 0.5) / camera.zoom, camera.y + (sy - H * 0.5) / camera.zoom
end

local function tileAtScreen(sx, sy)
    local wx, wy = worldPoint(sx, sy)
    return math.floor(wx / TILE), math.floor(wy / TILE)
end

local function countInventory(id)
    return inventory[id] or 0
end

local function solarFactor()
    -- A slower 15-minute cycle with linear sunrise and sunset.
    -- New factories begin at full morning daylight; no sine-wave time acceleration.
    local phase = (clock + 120) % 900
    if phase < 120 then
        return 0.04 + 0.96 * (phase / 120)
    elseif phase < 480 then
        return 1
    elseif phase < 600 then
        return 1 - 0.96 * ((phase - 480) / 120)
    end
    return 0.04
end

local function powerOutputFor(building, dt)
    local p = def(building.type).power or {}
    local output = p.generateW or 0
    if p.solar then output *= solarFactor() end
    if p.wind then output *= 0.72 + 0.22 * math.sin(clock * 0.09 + building.id) end
    if p.steam then
        local steamUnits = clamp(tonumber(building.steamBuffer) or 0, 0, 1)
        local minTemp = p.steamMinTempC or 76
        local tempFactor = clamp(((tonumber(building.steamTempC) or THERMAL.ambientTempC) - minTemp) / math.max(1, 125 - minTemp), 0, 1)
        output *= steamUnits * tempFactor
    end
    return math.max(0, output)
end

local function addBuilding(id, gx, gy, direction, level)
    local b = {
        id = nextBuildingId,
        type = id,
        gx = gx,
        gy = gy,
        dir = direction or 0,
        level = level or 1,
        timer = 0,
        buffer = 0,
        buffers = {},
        bufferTemps = {},
        processTempC = THERMAL.ambientTempC,
        split = 0,
        routeCursor = 0,
        produced = 0,
        energyJ = 0,
        fluidAmount = 0,
        fluidTempC = THERMAL.ambientTempC,
        steamBuffer = 0,
        steamTempC = THERMAL.ambientTempC,
        powerRatio = 0,
    }
    nextBuildingId += 1
    buildings[#buildings + 1] = b
    rebuildLookup()
    return b
end

local function removeWiresFor(id)
    for i = #wires, 1, -1 do
        local wire = wires[i]
        if (wire.from or wire.a) == id or (wire.to or wire.b) == id then table.remove(wires, i) end
    end
end

local function pruneOutOfRangeWires()
    local byId = {}
    for _, building in ipairs(buildings) do byId[building.id] = building end
    local removed = 0
    for i = #wires, 1, -1 do
        local wire = wires[i]
        local source = byId[wire.from or wire.a]
        local target = byId[wire.to or wire.b]
        local invalid = not source or not target or source.id == target.id
        if not invalid then
            local sourceW, sourceH = footprintSize(source.type, source.dir)
            local targetW, targetH = footprintSize(target.type, target.dir)
            local ax, ay = (source.gx + sourceW * 0.5) * TILE, (source.gy + sourceH * 0.5) * TILE
            local bx, by = (target.gx + targetW * 0.5) * TILE, (target.gy + targetH * 0.5) * TILE
            local distance = math.sqrt((ax - bx)^2 + (ay - by)^2) / TILE
            local reach = (def(source.type).power or {}).wireReach or 6
            invalid = distance > reach + 0.001
        end
        if invalid then
            table.remove(wires, i)
            removed += 1
        end
    end
    return removed
end

local function orientLegacyWiresFromSources(legacyPairs)
    if #legacyPairs == 0 then return end
    local byId, neighbors, distance = {}, {}, {}
    for _, building in ipairs(buildings) do
        byId[building.id] = building
        neighbors[building.id] = {}
        local power = def(building.type).power or {}
        if (power.generateW or 0) > 0 or (power.storageJ and (building.energyJ or 0) > 0) then
            distance[building.id] = 0
        end
    end
    for _, pair in ipairs(legacyPairs) do
        if byId[pair.a] and byId[pair.b] then
            neighbors[pair.a][#neighbors[pair.a] + 1] = pair.b
            neighbors[pair.b][#neighbors[pair.b] + 1] = pair.a
        end
    end
    local queue = {}
    for id in pairs(distance) do queue[#queue + 1] = id end
    local head = 1
    while head <= #queue do
        local id = queue[head]
        head += 1
        for _, nextId in ipairs(neighbors[id] or {}) do
            if distance[nextId] == nil then
                distance[nextId] = distance[id] + 1
                queue[#queue + 1] = nextId
            end
        end
    end
    for _, pair in ipairs(legacyPairs) do
        local fromDistance, toDistance = distance[pair.a], distance[pair.b]
        if fromDistance and toDistance and fromDistance > toDistance then
            wires[pair.index].from, wires[pair.index].to = pair.b, pair.a
        elseif fromDistance and toDistance and fromDistance < toDistance then
            wires[pair.index].from, wires[pair.index].to = pair.a, pair.b
        end
    end
end

local function newFactory()
    clock = 0
    buildings = {}
    buildingAt = {}
    items = {}
    wires = {}
    powerNetworks = {}
    powerSummary = { generationW = 0, demandW = 0, servedW = 0, storedJ = 0, lossW = 0, networks = 0 }
    inventory = {}
    for _, definition in ipairs(BUILDINGS) do inventory[definition.id] = 0 end
    inventory.item_pipe = 16
    inventory.fluid_pipe = 10
    inventory.coal_extractor = 1
    inventory.van_depot = 1
    inventory.wind_turbine = 1
    inventory.research_center = 1
    inventory.electric_pole = 6
    unlocked = {}
    for _, tech in ipairs(TECH) do unlocked[tech.id] = false end
    money, rp = 650, 0
    nextBuildingId = 1
    selectedBuilding, moveBuildingId, wireStart = nil, nil, nil
    wireColorIndex, flashlightEnabled = 1, true
    pendingPlace = nil
    currentTool, selectedBuild, buildRotation = "build", "item_pipe", 0
    buildInventoryPage = 1
    local cx, cy = 500, 500
    autosaveTimer = 0
    camera.x, camera.y, camera.zoom = (cx + 0.5) * TILE, (cy + 0.5) * TILE, 1.0
    screen = "game"
    say("Starter kit ready: connect the wind turbine through poles, then start extracting coal.")
end

local function cleanName(name)
    name = string.gsub(name or "", "[^%w _%-]", "")
    name = string.gsub(name, "^%s+", "")
    name = string.gsub(name, "%s+$", "")
    if #name > 22 then name = string.sub(name, 1, 22) end
    return name
end

local function slotKey(name)
    local s = string.lower(cleanName(name))
    s = string.gsub(s, "%s+", "_")
    return "factory_slot_" .. s
end

local function refreshSlots()
    local raw = storage.get("factory_slots")
    if raw then
        local ok, decoded = pcall(Json.decode, raw)
        if ok and type(decoded) == "table" then slots = decoded else slots = {} end
    else
        slots = {}
    end
end

local function savePayload(name)
    local savedBuildings, savedItems, savedWires = {}, {}, {}
    for _, b in ipairs(buildings) do
        savedBuildings[#savedBuildings + 1] = {
            id = b.id, type = b.type, gx = b.gx, gy = b.gy, dir = b.dir,
            level = b.level, timer = b.timer, buffer = b.buffer, buffers = table.clone(b.buffers or {}),
            bufferTemps = table.clone(b.bufferTemps or {}), processTempC = b.processTempC or THERMAL.ambientTempC,
            split = b.split, routeCursor = b.routeCursor or 0, produced = b.produced,
            energyJ = b.energyJ or 0, fluidAmount = b.fluidAmount or 0, fluidTempC = b.fluidTempC or THERMAL.ambientTempC,
            steamBuffer = b.steamBuffer or 0, steamTempC = b.steamTempC or THERMAL.ambientTempC,
        }
    end
    for _, it in ipairs(items) do
        savedItems[#savedItems + 1] = {
            gx = it.gx, gy = it.gy, dir = it.dir, progress = it.progress,
            kind = it.kind, channel = it.channel or "item", temperatureC = it.temperatureC,
            wait = it.wait or 0, pendingRoute = it.pendingRoute == true,
        }
    end
    for _, wire in ipairs(wires) do
        savedWires[#savedWires + 1] = { from = wire.from or wire.a, to = wire.to or wire.b, color = wire.color or 1, maxW = wire.maxW or 1800, efficiency = wire.efficiency or 0.985 }
    end
    return {
        version = 5, name = name, money = money, rp = rp, flashlightEnabled = flashlightEnabled, wireColorIndex = wireColorIndex,
        buildings = savedBuildings, items = savedItems, wires = savedWires,
        inventory = table.clone(inventory), unlocked = table.clone(unlocked),
        nextBuildingId = nextBuildingId,
        camera = { x = camera.x, y = camera.y, zoom = camera.zoom },
    }
end

local function persistSlots()
    pcall(function() storage.set("factory_slots", Json.encode(slots)) end)
end

local function saveFactory(name, autosave)
    name = cleanName(name)
    if name == "" then name = "My Factory" end
    local payload = savePayload(name)
    local encoded = Json.encode(payload)
    if autosave then
        storage.set("factory_autosave", encoded)
        return true
    end
    local key = slotKey(name)
    storage.set(key, encoded)
    local found = false
    for _, slot in ipairs(slots) do
        if slot.key == key then
            slot.name = name
            slot.savedAt = time.now()
            found = true
            break
        end
    end
    if not found then slots[#slots + 1] = { name = name, key = key, savedAt = time.now() } end
    table.sort(slots, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    persistSlots()
    saveName = name
    say("Saved: " .. name, "quiet")
    sfx("build", { volume = 0.35, pitch = 1.25 })
    return true
end

local function applyPayload(data)
    if type(data) ~= "table" or type(data.buildings) ~= "table" then
        say("That save file is not a valid factory.", "error")
        return false
    end
    buildings = data.buildings or {}
    items = data.items or {}
    wires = data.wires or {}
    local legacyIds = {
        conveyor = "item_pipe", fast_belt = "item_pipe", pipe = "item_pipe",
        extractor = "iron_extractor", seller = "van_depot", lab = "research_center",
    }
    local migratedExtractor = false
    for _, b in ipairs(buildings) do
        if b.type == "extractor" then migratedExtractor = true end
        b.type = legacyIds[b.type] or b.type
    end
    local oldInventory = data.inventory or {}
    if (tonumber(oldInventory.extractor) or 0) > 0 then migratedExtractor = true end
    inventory = {}
    for _, definition in ipairs(BUILDINGS) do inventory[definition.id] = 0 end
    for oldId, count in pairs(oldInventory) do
        local newId = legacyIds[oldId] or oldId
        if inventory[newId] ~= nil then inventory[newId] += tonumber(count) or 0 end
    end
    unlocked = data.unlocked or {}
    if migratedExtractor then unlocked.metalworks = true end
    flashlightEnabled = data.flashlightEnabled ~= false
    wireColorIndex = clamp(tonumber(data.wireColorIndex) or 1, 1, 2)
    money = tonumber(data.money) or 0
    rp = tonumber(data.rp) or 0
    nextBuildingId = tonumber(data.nextBuildingId) or (#buildings + 1)
    for _, b in ipairs(buildings) do
        b.dir = b.dir or 0
        b.timer = b.timer or 0
        b.buffer = b.buffer or 0
        b.buffers = b.buffers or {}
        b.bufferTemps = b.bufferTemps or {}
        b.processTempC = tonumber(b.processTempC) or THERMAL.ambientTempC
        if b.type == "assembler" and (b.buffer or 0) > 0 and (b.buffers.plate or 0) == 0 then
            b.buffers.plate = b.buffer
        end
        b.split = b.split or 0
        b.routeCursor = b.routeCursor or 0
        b.produced = b.produced or 0
        b.energyJ = math.max(0, tonumber(b.energyJ) or 0)
        b.fluidAmount = math.max(0, tonumber(b.fluidAmount) or 0)
        b.fluidTempC = tonumber(b.fluidTempC) or THERMAL.ambientTempC
        b.steamBuffer = math.max(0, tonumber(b.steamBuffer) or 0)
        b.steamTempC = tonumber(b.steamTempC) or THERMAL.ambientTempC
        b.powerRatio = 0
        b.level = b.level or 1
        if b.id >= nextBuildingId then nextBuildingId = b.id + 1 end
    end
    local legacyWirePairs = {}
    for index, wire in ipairs(wires) do
        local isLegacy = wire.from == nil and wire.to == nil and wire.a ~= nil and wire.b ~= nil
        wire.from = tonumber(wire.from or wire.a)
        wire.to = tonumber(wire.to or wire.b)
        if isLegacy then legacyWirePairs[#legacyWirePairs + 1] = { index = index, a = wire.from, b = wire.to } end
        wire.color = clamp(tonumber(wire.color) or 1, 1, 2)
        wire.maxW = tonumber(wire.maxW) or 1800
        wire.efficiency = clamp(tonumber(wire.efficiency) or 0.985, 0.5, 1)
        wire.lastW = 0
    end
    orientLegacyWiresFromSources(legacyWirePairs)
    local removedLegacyWires = pruneOutOfRangeWires()
    for _, it in ipairs(items) do
        it.progress = it.progress or 0
        it.channel = it.channel or "item"
        if it.kind == "water" then it.kind = "cold_water" end
        if it.channel == "fluid" then it.temperatureC = tonumber(it.temperatureC) or THERMAL.defaultTemperature(it.kind) end
        it.wait = it.wait or 0
        it.pendingRoute = it.pendingRoute == true
    end
    for _, definition in ipairs(BUILDINGS) do
        if inventory[definition.id] == nil then inventory[definition.id] = 0 end
    end
    for _, tech in ipairs(TECH) do
        if unlocked[tech.id] == nil then unlocked[tech.id] = false end
    end
    if data.camera then
        camera.x = data.camera.x or WORLD_W * 0.5
        camera.y = data.camera.y or WORLD_H * 0.5
        camera.zoom = clamp(data.camera.zoom or 1, 0.35, 2.6)
    end
    rebuildLookup()
    selectedBuilding, moveBuildingId, wireStart = nil, nil, nil
    pendingPlace = nil
    screen = "game"
    autosaveTimer = 0
    if removedLegacyWires > 0 then
        say("Factory loaded. " .. removedLegacyWires .. " out-of-range wire(s) were removed; reconnect them through poles.", "quiet")
    else
        say("Factory loaded.", "quiet")
    end
    return true
end

local function loadSave(key)
    local raw = storage.get(key)
    if not raw then say("Save not found.", "error") return false end
    local ok, data = pcall(Json.decode, raw)
    if not ok then say("Save data could not be read.", "error") return false end
    return applyPayload(data)
end

local function deleteSave(index)
    local slot = slots[index]
    if not slot then return end
    pcall(function() storage.delete(slot.key) end)
    table.remove(slots, index)
    persistSlots()
    selectedSave = clamp(selectedSave, 1, math.max(1, #slots))
    say("Deleted " .. slot.name)
end

local function tryAutosave()
    local raw = storage.get("factory_autosave")
    if not raw then return false end
    local ok, data = pcall(Json.decode, raw)
    if not ok then return false end
    return applyPayload(data)
end

local function isUnlocked(building)
    return not building.tech or unlocked[building.tech] == true
end

local function connectedOutputPort(building, itemKind, preferredId, desiredSide, roundRobin, channel)
    channel = channel or "item"
    local candidates = {}
    for _, sourcePort in ipairs(def(building.type).ports or {}) do
        if sourcePort.role == "output" and (sourcePort.channel or "item") == channel
            and (not preferredId or sourcePort.id == preferredId) then
            local port = orientedPort(building, sourcePort)
            if (desiredSide == nil or port.side == desiredSide) and portAccepts(port, itemKind) then
                local dx, dy = directionDelta(port.side)
                local nextX, nextY = port.gx + dx, port.gy + dy
                local destination = atTile(nextX, nextY)
                if destination and portAt(destination, nextX, nextY, "input", (port.side + 2) % 4, itemKind, channel) then
                    candidates[#candidates + 1] = port
                end
            end
        end
    end
    if #candidates == 0 then return nil end
    if roundRobin then
        building.routeCursor = (building.routeCursor or 0) + 1
        return candidates[((building.routeCursor - 1) % #candidates) + 1]
    end
    return candidates[1]
end

-- A conduit prefers to continue straight, but will take any connected side
-- other than the side it entered from. This is what makes pipe bends work.
local function connectedPipeOutput(building, itemKind, incomingDirection, channel)
    channel = channel or "item"
    local candidates = {}
    local straight = nil
    local backDirection = (incomingDirection + 2) % 4
    for _, sourcePort in ipairs(def(building.type).ports or {}) do
        if sourcePort.role == "output" and (sourcePort.channel or "item") == channel then
            local port = orientedPort(building, sourcePort)
            if port.side ~= backDirection and portAccepts(port, itemKind) then
                local dx, dy = directionDelta(port.side)
                local nx, ny = port.gx + dx, port.gy + dy
                local destination = atTile(nx, ny)
                if destination and portAt(destination, nx, ny, "input", (port.side + 2) % 4, itemKind, channel) then
                    if port.side == incomingDirection then straight = port
                    else candidates[#candidates + 1] = port end
                end
            end
        end
    end
    if straight then return straight end
    if #candidates == 0 then return nil end
    building.routeCursor = (building.routeCursor or 0) + 1
    return candidates[((building.routeCursor - 1) % #candidates) + 1]
end

local function spawnAtOutput(building, itemKind, port, channel, temperatureC)
    if not port then return false end
    channel = channel or port.channel or "item"
    items[#items + 1] = {
        gx = port.gx, gy = port.gy, dir = port.side,
        progress = 0, kind = itemKind, channel = channel,
        temperatureC = if channel == "fluid" then (temperatureC or THERMAL.defaultTemperature(itemKind)) else nil,
        wait = 0.18, pendingRoute = false,
    }
    building.produced = (building.produced or 0) + 1
    return true
end

local function placeBuilding(id, gx, gy)
    if countInventory(id) <= 0 then say("No " .. def(id).name .. " in inventory.", "error") return false end
    if not isUnlocked(def(id)) then say("Research required.", "error") return false end
    local valid, reason = canPlaceBuilding(id, gx, gy, buildRotation)
    if not valid then
        say(reason == "outside map" and "The full footprint must fit inside the map." or "The full building footprint is occupied.", "error")
        return false
    end
    inventory[id] -= 1
    local b = addBuilding(id, gx, gy, buildRotation, 1)
    selectedBuilding = b.id
    sfx("build", { volume = 0.5, pitch = 0.95 + math.random() * 0.1 })
    say(def(id).name .. " " .. sizeLabel(def(id), buildRotation) .. " placed", "quiet")
    return true
end

local function sellValue(kind)
    if kind == "ore" then return 4 end
    if kind == "plate" then return 13 end
    if kind == "gear" then return 36 end
    if kind == "slag" then return 2 end
    return 1
end

local function itemName(kind)
    if kind == "ore" then return "Raw Ore" end
    if kind == "plate" then return "Metal Plate" end
    if kind == "cold_water" or kind == "water" then return "Cold Water" end
    if kind == "hot_water" then return "Hot Water" end
    if kind == "steam" then return "Steam" end
    if kind == "gear" then return "Precision Gear" end
    if kind == "slag" then return "Foundry Slag" end
    return tostring(kind or "Unknown Item")
end

local function recipeHasInputs(building, recipe)
    for itemKind, amount in pairs(recipe.inputs or {}) do
        if (building.buffers[itemKind] or 0) < amount then return false end
    end
    return true
end

local function recipeOutputPorts(building, recipe)
    local selected = {}
    for index, output in ipairs(recipe.outputs or {}) do
        if (output.count or 1) > 0 then
            local channel = output.channel or "item"
            local port = connectedOutputPort(building, output.item, output.port, nil, false, channel)
            if not port then return nil end
            selected[index] = port
        end
    end
    return selected
end

local function tryRunRecipe(building)
    local recipe = def(building.type).recipe
    if not recipe or (building.timer or 0) > 0 then return false end
    if not recipeHasInputs(building, recipe) then return false end
    local selectedPorts = recipeOutputPorts(building, recipe)
    if not selectedPorts then return false end

    local outputTemperatures = {}
    for index, output in ipairs(recipe.outputs or {}) do
        local temperatureC = output.temperatureC
        if output.temperatureFromInput then
            local inputKind = output.temperatureFromInput
            local inputTemp = (building.bufferTemps or {})[inputKind] or THERMAL.defaultTemperature(inputKind)
            temperatureC = clamp(inputTemp + (output.temperatureOffset or 0),
                output.temperatureMinC or 0, output.temperatureMaxC or 150)
        end
        outputTemperatures[index] = temperatureC
    end
    for itemKind, amount in pairs(recipe.inputs or {}) do
        building.buffers[itemKind] = math.max(0, (building.buffers[itemKind] or 0) - amount)
        if building.buffers[itemKind] <= 0 then
            building.bufferTemps[itemKind] = nil
        end
    end
    for index, output in ipairs(recipe.outputs or {}) do
        local amount = output.count or 1
        local temperatureC = outputTemperatures[index]
        if output.channel == "fluid" and (output.item == "steam" or output.item == "hot_water") then
            building.processTempC = temperatureC or THERMAL.defaultTemperature(output.item)
        end
        for _ = 1, amount do
            spawnAtOutput(building, output.item, selectedPorts[index], output.channel, temperatureC)
        end
    end
    building.timer = (recipe.seconds or 1) / math.max(1, building.level or 1)
    return true
end

local function setItemOnPort(item, port, waitTime)
    item.gx, item.gy = port.gx, port.gy
    item.dir = port.side
    item.progress = 0
    item.wait = waitTime or 0
    item.pendingRoute = false
end

local function resolvePendingRoute(item, building)
    local machine = def(building.type).machine
    local port = connectedOutputPort(building, item.kind, nil, nil, machine == "splitter", item.channel or "item")
    if not port then return false end
    setItemOnPort(item, port, 0.06)
    return true
end

local function routeItem(item, dt)
    if item.wait and item.wait > 0 then
        item.wait = math.max(0, item.wait - dt)
        return true
    end

    local channel = item.channel or "item"
    local source = atTile(item.gx, item.gy)
    if item.pendingRoute then
        if source and resolvePendingRoute(item, source) then return true end
        return true
    end

    local sourceDefinition = source and def(source.type) or nil
    local speed = sourceDefinition and sourceDefinition.speed or 2.25
    if sourceDefinition and sourceDefinition.machine == "belt" then
        speed = speed * (1 + ((source.level or 1) - 1) * 0.15)
    elseif sourceDefinition and sourceDefinition.machine == "pipe" then
        speed = speed * (1 + ((source.level or 1) - 1) * 0.08)
    end
    local machinePower = source and (def(source.type).power or {}).demandW or 0
    local movementRatio = if machinePower > 0 then (source.powerRatio or 0) else 1
    item.progress = (item.progress or 0) + dt * speed * movementRatio

    local loops = 0
    while item.progress >= 1 and loops < 3 do
        loops += 1
        local dx, dy = directionDelta(item.dir)
        local nx, ny = item.gx + dx, item.gy + dy
        if not tileInside(nx, ny) then item.progress = 0.96 return true end
        local destination = atTile(nx, ny)
        if not destination then item.progress = 0.96 return true end
        local inputPort = portAt(destination, nx, ny, "input", (item.dir + 2) % 4, item.kind, channel)
        if not inputPort then item.progress = 0.96 return true end

        local destinationDefinition = def(destination.type)
        local machine = destinationDefinition.machine
        local destinationDemand = (destinationDefinition.power or {}).demandW or 0
        if destinationDemand > 0 and (destination.powerRatio or 0) <= 0 then
            item.progress = 0.96
            return true
        end
        item.progress -= 1

        if machine == "belt" then
            local outputPort = portAt(destination, nx, ny, "output", nil, item.kind, channel)
            if not outputPort then item.progress = 0.96 return true end
            item.gx, item.gy = nx, ny
            item.dir = outputPort.side
        elseif machine == "pipe" then
            local outputPort = connectedPipeOutput(destination, item.kind, item.dir, channel)
            if not outputPort then item.progress = 0.96 return true end
            item.gx, item.gy = nx, ny
            item.dir = outputPort.side
        elseif machine == "splitter" or machine == "router" then
            item.gx, item.gy = nx, ny
            item.pendingRoute = true
            if not resolvePendingRoute(item, destination) then
                item.progress = 0
                return true
            end
        elseif machine == "recipe" then
            destination.buffers = destination.buffers or {}
            if channel == "fluid" then
                destination.bufferTemps = destination.bufferTemps or {}
                local buffered = destination.buffers[item.kind] or 0
                local oldTemp = destination.bufferTemps[item.kind] or THERMAL.defaultTemperature(item.kind)
                destination.bufferTemps[item.kind] = (oldTemp * buffered + THERMAL.temperature(item)) / (buffered + 1)
            end
            destination.buffers[item.kind] = (destination.buffers[item.kind] or 0) + 1
            removeItem(item)
            tryRunRecipe(destination)
            return false
        elseif machine == "seller" then
            if channel ~= "item" then item.progress = 0.96 return true end
            money += sellValue(item.kind) * (destination.level or 1)
            destination.produced = (destination.produced or 0) + 1
            if destination.produced % 5 == 0 then
                sfx("cash", { volume = 0.24, pitch = 1.0 + math.random() * 0.12 })
            end
            removeItem(item)
            return false
        elseif machine == "lab" then
            if channel ~= "item" then item.progress = 0.96 return true end
            local points = if item.kind == "coal" then 2 elseif item.kind == "ore" then 2 elseif item.kind == "plate" then 4 elseif item.kind == "gear" then 10 else 1
            rp += points * (destination.level or 1)
            destination.produced = (destination.produced or 0) + 1
            removeItem(item)
            return false
        elseif machine == "fluid_tank" then
            if channel ~= "fluid" then item.progress = 0.96 return true end
            local oldAmount = destination.fluidAmount or 0
            local capacity = destinationDefinition.fluidCapacity or 200
            if oldAmount >= capacity then item.progress = 0.96 return true end
            local incomingTemp = THERMAL.temperature(item)
            destination.fluidTempC = ((destination.fluidTempC or THERMAL.ambientTempC) * oldAmount + incomingTemp) / (oldAmount + 1)
            destination.fluidAmount = math.min(capacity, oldAmount + 1)
            destination.produced = (destination.produced or 0) + 1
            removeItem(item)
            return false
        elseif machine == "steam_turbine" then
            if channel ~= "fluid" or item.kind ~= "steam" then item.progress = 0.96 return true end
            local power = destinationDefinition.power or {}
            local capacity = power.steamCapacity or 3
            local stored = destination.steamBuffer or 0
            if stored >= capacity then item.progress = 0.96 return true end
            local hotPort = connectedOutputPort(destination, "hot_water", "hot_out", nil, false, "fluid")
            if not hotPort then item.progress = 0.96 return true end
            local incomingTemp = THERMAL.temperature(item)
            destination.steamTempC = ((destination.steamTempC or incomingTemp) * stored + incomingTemp) / (stored + 1)
            destination.steamBuffer = math.min(capacity, stored + 1)
            spawnAtOutput(destination, "hot_water", hotPort, "fluid", math.max(70, incomingTemp - 34))
            removeItem(item)
            return false
        else
            item.progress = 0.96
            return true
        end
    end
    return true
end

local function allocatePower(dt)
    powerNetworks = {}
    powerSummary = { generationW = 0, demandW = 0, servedW = 0, storedJ = 0, lossW = 0, networks = 0 }
    if dt <= 0 then return end

    local byId, links, outgoing, outgoingWires, edgeLinks = {}, {}, {}, {}, {}
    for _, b in ipairs(buildings) do
        byId[b.id] = b
        links[b.id] = {}
        outgoing[b.id] = {}
        outgoingWires[b.id] = {}
        edgeLinks[b.id] = {}
        local p = def(b.type).power or {}
        b.powerRatio = (p.demandW or 0) > 0 and 0 or 1
        b.powerReceivedW = 0
        if p.storageJ then b.energyJ = clamp(tonumber(b.energyJ) or 0, 0, p.storageJ) end
        b.powerOutputW = powerOutputFor(b, dt)
    end

    -- The graph is weakly connected for display/grouping, but power only follows
    -- the explicit from -> to direction. Wire color is visual and pole-supported.
    for _, wire in ipairs(wires) do
        local fromId, toId = wire.from or wire.a, wire.to or wire.b
        if byId[fromId] and byId[toId] and fromId ~= toId then
            wire.from, wire.to = fromId, toId
            wire.maxW = tonumber(wire.maxW) or 1800
            wire.efficiency = clamp(tonumber(wire.efficiency) or 0.985, 0.5, 1)
            wire.color = clamp(tonumber(wire.color) or 1, 1, 2)
            wire.lastW = 0
            links[fromId][#links[fromId] + 1] = toId
            links[toId][#links[toId] + 1] = fromId
            outgoing[fromId][#outgoing[fromId] + 1] = toId
            outgoingWires[fromId][#outgoingWires[fromId] + 1] = wire
            edgeLinks[fromId][#edgeLinks[fromId] + 1] = wire
            edgeLinks[toId][#edgeLinks[toId] + 1] = wire
        end
    end

    local visited = {}
    for _, root in ipairs(buildings) do
        if not visited[root.id] then
            local group = {}
            local queue, head = { root.id }, 1
            visited[root.id] = true
            while head <= #queue do
                local id = queue[head]
                head += 1
                group[#group + 1] = byId[id]
                for _, nextId in ipairs(links[id]) do
                    if not visited[nextId] then
                        visited[nextId] = true
                        queue[#queue + 1] = nextId
                    end
                end
            end

            -- Begin at live generators and charged batteries, then follow only
            -- outgoing wires. A pole can relay power, but never sends it upstream.
            local reachable, forwardQueue, forwardHead = {}, {}, 1
            for _, member in ipairs(group) do
                local p = def(member.type).power or {}
                if (member.powerOutputW or 0) > 0 or (p.storageJ and (member.energyJ or 0) > 0) then
                    reachable[member.id] = true
                    forwardQueue[#forwardQueue + 1] = member.id
                end
            end
            while forwardHead <= #forwardQueue do
                local id = forwardQueue[forwardHead]
                forwardHead += 1
                for _, nextId in ipairs(outgoing[id] or {}) do
                    if not reachable[nextId] then
                        reachable[nextId] = true
                        forwardQueue[#forwardQueue + 1] = nextId
                    end
                end
            end

            local groupWires, activeWireSet = {}, {}
            local cableCapacityW, efficiencyTotal, cableCount = 0, 0, 0
            for _, member in ipairs(group) do
                if reachable[member.id] then
                    for _, wire in ipairs(outgoingWires[member.id] or {}) do
                        if reachable[wire.to] and not activeWireSet[wire] then
                            activeWireSet[wire] = true
                            groupWires[#groupWires + 1] = wire
                            cableCapacityW += wire.maxW
                            efficiencyTotal += wire.efficiency
                            cableCount += 1
                        end
                    end
                end
            end

            local generatorW, demandW, storageJ = 0, 0, 0
            local batteryDischargeW, batteryChargeW = 0, 0
            local consumers, batteries, groupGeneratorW = {}, {}, {}
            for _, member in ipairs(group) do
                local p = def(member.type).power or {}
                local output = if reachable[member.id] then (member.powerOutputW or 0) else 0
                if output > 0 then
                    generatorW += output
                    groupGeneratorW[#groupGeneratorW + 1] = { building = member, outputW = output }
                end
                local demand = p.demandW or 0
                if demand > 0 then
                    demandW += demand
                    consumers[#consumers + 1] = {
                        building = member, demandW = demand,
                        priority = p.priority or 1, reachable = reachable[member.id] == true,
                    }
                end
                if p.storageJ and reachable[member.id] then
                    storageJ += member.energyJ or 0
                    local batteryEfficiency = math.sqrt(clamp(p.roundTripEfficiency or 1, 0.01, 1))
                    batteryDischargeW += math.min(p.maxDischargeW or 0, (member.energyJ or 0) * batteryEfficiency / dt)
                    batteryChargeW += p.maxChargeW or 0
                    batteries[#batteries + 1] = member
                end
            end
            table.sort(consumers, function(a, b)
                if a.priority == b.priority then return a.building.id < b.building.id end
                return a.priority > b.priority
            end)

            local efficiency = if cableCount > 0 then efficiencyTotal / cableCount else 1
            local transmissionCapacity = if cableCount > 0 then cableCapacityW else math.huge
            local possibleDeliveryW = math.min(transmissionCapacity * efficiency, (generatorW + batteryDischargeW) * efficiency)
            local remainingW, servedW, outages = possibleDeliveryW, 0, 0
            for _, consumer in ipairs(consumers) do
                local suppliedW = if consumer.reachable then math.min(consumer.demandW, remainingW) else 0
                consumer.building.powerRatio = clamp(suppliedW / consumer.demandW, 0, 1)
                consumer.building.powerReceivedW = suppliedW
                remainingW = math.max(0, remainingW - suppliedW)
                servedW += suppliedW
                if suppliedW + 0.001 < consumer.demandW then outages += 1 end
            end

            local sourceRequiredW = if servedW > 0 then servedW / efficiency else 0
            local generatorUsedW = math.min(generatorW, sourceRequiredW)
            local batteryUsedW = math.max(0, sourceRequiredW - generatorW)
            local batteryNeedJ = batteryUsedW * dt
            for _, member in ipairs(batteries) do
                if batteryNeedJ <= 0 then break end
                local p = def(member.type).power or {}
                local batteryEfficiency = math.sqrt(clamp(p.roundTripEfficiency or 1, 0.01, 1))
                local maxOutputJ = math.min((p.maxDischargeW or 0) * dt, (member.energyJ or 0) * batteryEfficiency)
                local outputJ = math.min(maxOutputJ, batteryNeedJ)
                member.energyJ = math.max(0, (member.energyJ or 0) - outputJ / batteryEfficiency)
                batteryNeedJ -= outputJ
            end

            local surplusW = math.max(0, generatorW - generatorUsedW)
            local cableRoomW = if cableCount > 0 then math.max(0, transmissionCapacity - sourceRequiredW) else math.huge
            local chargeBudgetW = math.min(surplusW, batteryChargeW, cableRoomW)
            local initialChargeBudgetW = chargeBudgetW
            for _, member in ipairs(batteries) do
                if chargeBudgetW <= 0 then break end
                local p = def(member.type).power or {}
                local capacityJ = p.storageJ or 0
                local freeJ = math.max(0, capacityJ - (member.energyJ or 0))
                local batteryEfficiency = math.sqrt(clamp(p.roundTripEfficiency or 1, 0.01, 1))
                local chargeW = math.min(p.maxChargeW or 0, chargeBudgetW, freeJ / (dt * efficiency * batteryEfficiency))
                local addedJ = chargeW * dt * efficiency * batteryEfficiency
                member.energyJ = math.min(capacityJ, (member.energyJ or 0) + addedJ)
                chargeBudgetW -= chargeW
            end

            local chargeFlowW = initialChargeBudgetW - chargeBudgetW
            local totalLineFlowW = sourceRequiredW + chargeFlowW
            local lossW = totalLineFlowW * (1 - efficiency)
            local wireLoadW = if cableCount > 0 then totalLineFlowW / cableCount else 0
            for _, wire in ipairs(groupWires) do wire.lastW = wireLoadW end

            local network = {
                buildings = #group, generators = #groupGeneratorW, consumers = #consumers,
                cables = cableCount, generationW = generatorW, demandW = demandW, servedW = servedW,
                storageJ = 0, lossW = lossW, capacityW = transmissionCapacity, efficiency = efficiency,
                outageCount = outages, solarFactor = solarFactor(),
            }
            for _, member in ipairs(group) do
                local p = def(member.type).power or {}
                if p.storageJ then network.storageJ += member.energyJ or 0 end
            end
            powerNetworks[#powerNetworks + 1] = network
            powerSummary.generationW += generatorW
            powerSummary.demandW += demandW
            powerSummary.servedW += servedW
            powerSummary.storedJ += network.storageJ
            powerSummary.lossW += lossW
        end
    end
    powerSummary.networks = #powerNetworks
end

local function updateFactory(dt)
    allocatePower(dt)
    for _, building in ipairs(buildings) do
        local definition = def(building.type)
        building.buffers = building.buffers or {}
        local p = definition.power or {}
        local powerRatio = if (p.demandW or 0) > 0 then (building.powerRatio or 0) else 1
        local poweredDt = dt * powerRatio
        if definition.machine == "fluid_tank" and (building.fluidAmount or 0) > 0 then
            building.fluidTempC = THERMAL.decay(building.fluidTempC or THERMAL.ambientTempC, dt, definition.insulation or 0)
        elseif definition.machine == "steam_turbine" and (building.steamBuffer or 0) > 0 then
            building.steamBuffer = math.max(0, building.steamBuffer - dt * (p.steamUsePerSecond or 0.38))
            if building.steamBuffer <= 0 then building.steamTempC = THERMAL.ambientTempC end
        end
        if definition.machine == "belt" then
            building.anim = ((building.anim or 0) + poweredDt * (definition.speed or 2.25)
                * (1 + ((building.level or 1) - 1) * 0.15) * TILE) % (TILE * 64)
        end
        if definition.machine == "producer" then
            building.timer = (building.timer or 0) + poweredDt
            local interval = (definition.interval or 2.7) / (1 + ((building.level or 1) - 1) * 0.2)
            if building.timer >= interval and powerRatio > 0 then
                local productChannel = definition.productChannel or "item"
                local port = connectedOutputPort(building, definition.product, nil, nil, false, productChannel)
                if port then
                    building.timer -= interval
                    spawnAtOutput(building, definition.product, port, productChannel)
                else
                    building.timer = math.min(building.timer, interval)
                end
            end
        elseif definition.machine == "recipe" then
            building.timer = math.max(0, (building.timer or 0) - poweredDt)
            if building.timer <= 0 and powerRatio > 0 then tryRunRecipe(building) end
        end
    end

    for i = #items, 1, -1 do
        local item = items[i]
        if (item.channel or "item") == "fluid" then
            local carrier = atTile(item.gx, item.gy)
            local insulation = carrier and def(carrier.type).thermalInsulation or 0
            item.temperatureC = THERMAL.decay(THERMAL.temperature(item), dt, insulation)
            if item.kind == "steam" and item.temperatureC < 55 then
                item.kind = "hot_water"
            elseif item.kind == "hot_water" and item.temperatureC < 42 then
                item.kind = "cold_water"
            end
        end
        local alive = routeItem(item, dt)
        if not alive and items[i] == item then table.remove(items, i) end
    end
end

-- ============================================================================
-- UI FOUNDATION
-- All menus and HUD are laid out on a "virtual" canvas (UI.w x UI.h) that is
-- scaled to the real screen with gfx.camera, so the layout cannot drift between
-- a 960x540 desktop window and a phone. Text is always measured before it is
-- drawn and shrunk / truncated to its box, so labels cannot spill out of panels.
-- ============================================================================
local HUD_H = 34
local BAR_H = 50

local PAL = {
    panel = 0x172a23f4, panel2 = 0x22392fff, panel3 = 0x2c473bff, border = 0x45705cff,
    text = 0xe7f0e2ff, muted = 0xa2bba9ff, dim = 0x7f988aff,
    gold = 0xf2d28fff, cyan = 0x8edbd0ff, purple = 0xbdb5f6ff, orange = 0xffb36aff,
    good = 0x8ee3a8ff, warn = 0xf2c76aff, bad = 0xff9a7aff,
    btn = 0x34594aff, btnOn = 0x6a9460ff, btnOff = 0x2b3633ff,
}

local function computeUI()
    W, H = gfx.size()
    local s = math.max(0.85, H / 460)
    s = math.min(s, W / 760)
    s = math.max(s, 0.5)
    UI.s, UI.w, UI.h = s, W / s, H / s
end

local function withAlpha(color, a)
    local base = color - color % 256
    return base + math.floor((color % 256) * clamp(a, 0, 1))
end

-- text metrics are cached: gfx.measure is called a lot while fitting labels
local measureCache, lineCache, measureCount = {}, {}, 0

local function textW(text, size)
    local bySize = measureCache[size]
    if not bySize then
        bySize = {}
        measureCache[size] = bySize
    end
    local w = bySize[text]
    if not w then
        w = (gfx.measure(text, size))
        bySize[text] = w
        measureCount += 1
        if measureCount > 3000 then measureCache, measureCount = {}, 0 end
    end
    return w
end

local function lineH(size)
    local h = lineCache[size]
    if not h then
        local _, mh = gfx.measure("Ag", size)
        h = mh or size
        lineCache[size] = h
    end
    return h
end

-- Shrinks text down to minSize, then truncates with "..." so it always fits maxW.
local function fitText(text, maxW, size, minSize)
    text = tostring(text)
    minSize = minSize or math.max(8, size - 2)
    local s = size
    while s > minSize and textW(text, s) > maxW do s -= 1 end
    if textW(text, s) <= maxW then return text, s end
    local lo, hi = 0, #text
    while lo < hi do
        local mid = math.ceil((lo + hi) / 2)
        if textW(string.sub(text, 1, mid) .. "...", s) <= maxW then lo = mid else hi = mid - 1 end
    end
    return string.sub(text, 1, lo) .. "...", s
end

local function drawText(text, x, y, size, color)
    gfx.text(tostring(text), x, y, size or 12, color or 0xffffffff)
end

local function drawFit(text, x, y, maxW, size, color, minSize)
    local t, s = fitText(text, maxW, size, minSize)
    gfx.text(t, x, y, s, color or 0xffffffff)
    return s
end

local function drawRight(text, rightX, y, size, color)
    text = tostring(text)
    gfx.text(text, rightX - textW(text, size), y, size, color or 0xffffffff)
end

local function drawCentered(text, cx, y, size, color)
    text = tostring(text)
    gfx.text(text, cx - textW(text, size) * 0.5, y, size, color or 0xffffffff)
end

-- Word-wraps into at most maxLines lines; the last line is truncated if needed.
local function wrapText(text, maxW, size, maxLines)
    local lines, current = {}, ""
    for word in string.gmatch(tostring(text), "%S+") do
        local candidate = current == "" and word or (current .. " " .. word)
        if textW(candidate, size) <= maxW or current == "" then
            current = candidate
        else
            lines[#lines + 1] = current
            current = word
        end
    end
    if current ~= "" then lines[#lines + 1] = current end
    if #lines > maxLines then
        local rest = table.concat(lines, " ", maxLines)
        for i = #lines, maxLines + 1, -1 do lines[i] = nil end
        lines[maxLines] = (fitText(rest, maxW, size, size))
    end
    return lines
end

local function commas(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if string.sub(out, 1, 1) == "," then out = string.sub(out, 2) end
    return out
end

local function blockUI(x, y, w, h)
    uiBlockers[#uiBlockers + 1] = { x = x, y = y, w = w, h = h }
end

local function panel(x, y, w, h, fill, border, noBlock)
    gfx.rrect(x + 2, y + 4, w, h, 9, 0x050d0b66)
    gfx.rrect(x, y, w, h, 9, border or PAL.border)
    gfx.rrect(x + 1, y + 1, w - 2, h - 2, 8, fill or PAL.panel)
    gfx.rrect(x + 4, y + 2, w - 8, 3, 2, 0xffffff12)
    if not noBlock then blockUI(x, y, w, h) end
end

local function button(x, y, w, h, label, action, style, disabled, size)
    local bg = style or PAL.btn
    if disabled then bg = PAL.btnOff end
    gfx.rrect(x, y + 2, w, h, 6, 0x050d0b88)
    gfx.rrect(x, y, w, h, 6, bg)
    gfx.rrect(x + 1, y + 1, w - 2, 3, 2, 0xffffff24)
    if label and label ~= "" then
        local labelSize = size or 11
        local t, s = fitText(label, w - 10, labelSize, 9)
        drawText(t, x + (w - textW(t, s)) * 0.5, y + (h - lineH(s)) * 0.5, s,
            disabled and 0x8d9a93ff or 0xf2f7efff)
    end
    if action then
        uiButtons[#uiButtons + 1] = { x = x, y = y, w = w, h = h, action = action, disabled = disabled == true }
    end
end

local function hitButton(x, y)
    for i = #uiButtons, 1, -1 do
        local b = uiButtons[i]
        if x >= b.x and y >= b.y and x <= b.x + b.w and y <= b.y + b.h then
            if not b.disabled then b.action() else sfx("error", { volume = 0.22, bus = "ui" }) end
            return true
        end
    end
    return false
end

local function insideBlocker(x, y)
    for _, r in ipairs(uiBlockers) do
        if x >= r.x and y >= r.y and x <= r.x + r.w and y <= r.y + r.h then return true end
    end
    return false
end

local function drawBuildingIcon(definition, x, y, size)
    local texture = getBuildingTexture(definition.id, 0)
    gfx.rrect(x, y, size, size, 5, 0x0f1f1aff)
    gfx.rrect(x + 1, y + 1, size - 2, size - 2, 4, 0x1c3329ff)
    local pad = math.max(2, size * 0.1)
    local box = size - pad * 2
    if texture then
        local footprint = definition.size or { w = 1, h = 1 }
        local fw, fh = footprint.w or 1, footprint.h or 1
        local scale = box / math.max(fw, fh)
        local dw, dh = fw * scale, fh * scale
        gfx.sprite(texture, x + (size - dw) * 0.5, y + (size - dh) * 0.5, dw, dh, 0xffffffff)
    else
        gfx.rrect(x + pad, y + pad, box, box, 3, definition.color)
        local short = definition.short or "?"
        local s = size < 28 and 8 or 10
        drawCentered(short, x + size * 0.5, y + (size - lineH(s)) * 0.5, s, 0xffffffff)
    end
end

local function formatPower(value)
    if value >= 1000000 then return string.format("%.2f MW", value / 1000000) end
    if value >= 1000 then return string.format("%.2f kW", value / 1000) end
    return string.format("%.0f W", value)
end

local function formatEnergy(value)
    if value >= 1000000 then return string.format("%.2f MJ", value / 1000000) end
    if value >= 1000 then return string.format("%.1f kJ", value / 1000) end
    return string.format("%.0f J", value)
end

local function techName(id)
    for _, tech in ipairs(TECH) do
        if tech.id == id then return tech.name end
    end
    return id or "research"
end

function game.techRequirements(tech)
    if tech.requiresAll then return tech.requiresAll end
    if tech.requires then return { tech.requires } end
    return {}
end

function game.techRequirementsMet(tech)
    for _, required in ipairs(game.techRequirements(tech)) do
        if unlocked[required] ~= true then return false end
    end
    return true
end

function game.techRequirementLabel(tech)
    local names = {}
    for _, required in ipairs(game.techRequirements(tech)) do names[#names + 1] = techName(required) end
    return #names > 0 and ("Requires " .. table.concat(names, " + ")) or "No prerequisites"
end

function game.techUnlockLabel(tech)
    local unlocks = tech.unlocks
    if type(unlocks) ~= "table" then return "Unlocks " .. def(unlocks).name end
    if #unlocks == 1 then return "Unlocks " .. def(unlocks[1]).name end
    return "Unlocks " .. #unlocks .. " advanced buildings"
end

-- ============================================================================
-- WORLD: terrain, decor, buildings, items, wires, cloud shadows
-- ============================================================================
local grassTints = {}
for i = 0, 5 do
    local d = i / 5
    grassTints[i + 1] = (0xf6 - math.floor(d * 34)) * 16777216 + (0xff - math.floor(d * 20)) * 65536
        + (0xf2 - math.floor(d * 40)) * 256 + 0xff
end

local latticeCache = {}
local function lattice(ix, iy)
    local key = ix * 4096 + iy
    local v = latticeCache[key]
    if not v then
        v = (math.sin(ix * 127.1 + iy * 311.7) * 43758.5453) % 1
        latticeCache[key] = v
    end
    return v
end

-- smooth value noise in [0,1]; scale = tiles per lattice cell
local function valueNoise(gx, gy, scale)
    local fx, fy = gx / scale, gy / scale
    local ix, iy = math.floor(fx), math.floor(fy)
    local tx, ty = fx - ix, fy - iy
    tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
    local a = lattice(ix, iy) * (1 - tx) + lattice(ix + 1, iy) * tx
    local b = lattice(ix, iy + 1) * (1 - tx) + lattice(ix + 1, iy + 1) * tx
    return a * (1 - ty) + b * ty
end

local function tileHash(gx, gy)
    return (math.sin(gx * 12.9898 + gy * 78.233) * 43758.5453) % 1
end

local function drawGrassFallback(gx, gy, x, y)
    local n = math.abs(gx * 73856093 + gy * 19349663) % 4
    local colors = { 0x4b8053ff, 0x52895aff, 0x47794eff, 0x56875aff }
    gfx.rect(x, y, TILE + 1, TILE + 1, colors[n + 1])
end

local tileVariant, tileTint = {}, {}

-- Draws the grass for the world rectangle visible around (cx, cy) at the given zoom.
local function drawTerrain(cx, cy, zoom)
    local halfW, halfH = W / zoom * 0.5, H / zoom * 0.5
    local minX = math.max(0, math.floor((cx - halfW) / TILE) - 1)
    local minY = math.max(0, math.floor((cy - halfH) / TILE) - 1)
    local maxX = math.min(MAP_W - 1, math.floor((cx + halfW) / TILE) + 1)
    local maxY = math.min(MAP_H - 1, math.floor((cy + halfH) / TILE) + 1)
    local cols = maxX - minX + 1
    local patchy = zoom >= 0.5

    -- pass 1: pick a variant and calculate per-tile illumination. Lights change
    -- the actual terrain tint in world space instead of painting big circles over it.
    local idx = 0
    local night = if screen == "game" then clamp(1 - solarFactor() * 1.25, 0, 1) else 0
    local activeLights = if screen == "game" then buildingTextures.__activeLights or {} else {}
    local flashlightRadius = 228 / math.max(zoom, 0.35)
    for gy = minY, maxY do
        for gx = minX, maxX do
            idx += 1
            tileVariant[idx] = math.abs(gx * 73856093 + gy * 19349663) % 4 + 1
            local baseTint = grassTints[3]
            if patchy then
                local n = valueNoise(gx, gy, 11) * 0.65 + valueNoise(gx, gy, 4) * 0.35
                baseTint = grassTints[clamp(math.floor(n * 6) + 1, 1, 6)]
            end
            local wx, wy = (gx + 0.5) * TILE, (gy + 0.5) * TILE
            local warmLight, coolLight = 0, 0
            if flashlightEnabled and night > 0.01 then
                local fx, fy = (wx - camera.x) / flashlightRadius, (wy - camera.y) / flashlightRadius
                local fall = math.max(0, 1 - math.sqrt(fx * fx + fy * fy))
                coolLight += 0.78 * fall * fall
            end
            for _, source in ipairs(activeLights) do
                local dx, dy = wx - source.x, wy - source.y
                if source.spot then
                    local along = dx * source.dx + dy * source.dy
                    local across = math.abs(dx * source.dy - dy * source.dx)
                    local spread = TILE * 1.25 + math.max(0, along) * 0.48
                    if along > 0 and along < source.radius and across < spread then
                        local fall = (1 - along / source.radius) * (1 - across / spread)
                        coolLight += source.strength * fall * fall
                    end
                else
                    local dist = math.sqrt(dx * dx + dy * dy)
                    if dist < source.radius then
                        local fall = 1 - dist / source.radius
                        warmLight += source.strength * fall * fall
                    end
                end
            end
            local ambient = 1 - night * 0.89
            local brightness = clamp(ambient + night * (warmLight + coolLight), 0.07, 1)
            local baseR = math.floor(baseTint / 16777216) % 256
            local baseG = math.floor(baseTint / 65536) % 256
            local baseB = math.floor(baseTint / 256) % 256
            local rr = math.floor(clamp(baseR * brightness + night * (warmLight * 30 + coolLight * 5), 0, 255))
            local gg = math.floor(clamp(baseG * brightness + night * (warmLight * 15 + coolLight * 18), 0, 255))
            local bb = math.floor(clamp(baseB * brightness + night * (coolLight * 36 - warmLight * 8), 0, 255))
            tileTint[idx] = rr * 16777216 + gg * 65536 + bb * 256 + 255
        end
    end
    -- pass 2: one run per grass texture (lets the renderer batch each texture)
    for variant = 1, 4 do
        local texture = grass[variant]
        for gy = minY, maxY do
            local row = (gy - minY) * cols
            for gx = minX, maxX do
                local i = row + (gx - minX) + 1
                if tileVariant[i] == variant then
                    if texture then
                        gfx.sprite(texture, gx * TILE, gy * TILE, TILE, TILE, tileTint[i])
                    else
                        drawGrassFallback(gx, gy, gx * TILE, gy * TILE)
                    end
                end
            end
        end
    end
    -- pass 3: sparse flowers, tufts and stones (skipped when zoomed far out)
    if zoom >= 0.6 and #decorImages > 0 then
        for gy = minY, maxY do
            for gx = minX, maxX do
                local h = tileHash(gx, gy)
                if h < 0.075 and not atTile(gx, gy) then
                    local image = decorImages[math.floor(h / 0.075 * #decorImages) % #decorImages + 1]
                    local i = (gy - minY) * cols + (gx - minX) + 1
                    if image then gfx.sprite(image, gx * TILE, gy * TILE, TILE, TILE, tileTint[i]) end
                end
            end
        end
    end
end

-- Cloud shadows live in WORLD space: each layer is a tileable shadow texture that is
-- repeated across the map and slides with the wind, so panning or zooming the camera
-- never drags the clouds along - only time moves them.
local function drawCloudShadows(left, top, right, bottom)
    local sun = solarFactor()
    local strength = 0.14 + 0.86 * sun
    for _, layer in ipairs(cloudLayers) do
        if layer.image then
            local size = layer.size
            local ox = (layer.ox + clock * layer.vx) % size
            local oy = (layer.oy + clock * layer.vy) % size
            local x0 = math.floor((left - ox) / size) * size + ox
            local y0 = math.floor((top - oy) / size) * size + oy
            local tint = 0xffffff00 + math.floor(255 * clamp(layer.strength * strength, 0, 1))
            for yy = y0, bottom, size do
                for xx = x0, right, size do
                    gfx.sprite(layer.image, xx, yy, size, size, tint)
                end
            end
        end
    end
end

local function directionVector(dir)
    return directionDelta(dir)
end

local function buildingCenter(b)
    local width, height = footprintSize(b.type, b.dir)
    return (b.gx + width * 0.5) * TILE, (b.gy + height * 0.5) * TILE
end

local function drawPortMarkers(building)
    for _, sourcePort in ipairs(def(building.type).ports or {}) do
        local port = orientedPort(building, sourcePort)
        local dx, dy = directionDelta(port.side)
        local cx = (port.gx + 0.5) * TILE
        local cy = (port.gy + 0.5) * TILE
        local edgeX = cx + dx * (TILE * 0.42)
        local edgeY = cy + dy * (TILE * 0.42)
        local color = if port.channel == "fluid" then 0x72cdeaff
            elseif port.role == "input" then 0x65d8caff else 0xffb36aff
        gfx.circle(edgeX, edgeY, 2.3, 0x13231dd0)
        gfx.circle(edgeX, edgeY, 1.45, color)
    end
end

local function drawWireNetwork()
    local byId = {}
    for _, building in ipairs(buildings) do byId[building.id] = building end
    for _, wire in ipairs(wires) do
        local source = byId[wire.from or wire.a]
        local target = byId[wire.to or wire.b]
        if source and target then
            local ax, ay = buildingCenter(source)
            local bx, by = buildingCenter(target)
            local utilization = (wire.lastW or 0) / math.max(1, wire.maxW or 1800)
            local baseColor = if (wire.color or 1) == 2 then 0x77b9f0ff else 0xe8b16aff
            local cableColor = if utilization >= 0.90 then 0xff816dff
                elseif utilization >= 0.65 then 0xf4d17dff else baseColor
            gfx.line(ax + 1, ay + 3, bx + 1, by + 3, 3, 0x0a14106a)
            gfx.line(ax, ay, bx, by, 3, 0x17231fff)
            gfx.line(ax, ay, bx, by, 1.6, cableColor)
            local dx, dy = bx - ax, by - ay
            local length = math.max(1, math.sqrt(dx * dx + dy * dy))
            local ux, uy = dx / length, dy / length
            local px, py = -uy, ux
            local mx, my = ax + ux * length * 0.68, ay + uy * length * 0.68
            gfx.line(mx, my, mx - ux * 8 + px * 4, my - uy * 8 + py * 4, 2, cableColor)
            gfx.line(mx, my, mx - ux * 8 - px * 4, my - uy * 8 - py * 4, 2, cableColor)
            for _, point in ipairs({ { ax, ay }, { bx, by } }) do
                gfx.circle(point[1], point[2], 4.2, 0x17231fff)
                gfx.circle(point[1], point[2], 2.8, cableColor)
                gfx.circle(point[1] - 0.8, point[2] - 0.8, 0.9, 0xffffffaa)
            end
        end
    end
end

local function drawBuildingShadow(b)
    local d = def(b.type)
    if d.machine == "belt" or d.machine == "pipe" then return end
    local width, height = footprintSize(b.type, b.dir)
    gfx.rrect(b.gx * TILE + 3, b.gy * TILE + 4, width * TILE, height * TILE, 3, 0x07140e55)
end

local function drawBuilding(b)
    local x, y = b.gx * TILE, b.gy * TILE
    local width, height = footprintSize(b.type, b.dir)
    local pixelW, pixelH = width * TILE, height * TILE
    local d = def(b.type)
    local machine = d.machine
    local texture = getBuildingTexture(b.type, b.dir)
    local power = d.power or {}
    local ratio = if (power.demandW or 0) > 0 then (b.powerRatio or 0) else 1
    local detailed = camera.zoom > 0.5
    local sceneNight = if screen == "game" then clamp(1 - solarFactor() * 1.25, 0, 1) else 0
    local spriteTint = 0xffffffff
    if sceneNight > 0.01 then
        local wx, wy = buildingCenter(b)
        local warmLight, coolLight = 0, 0
        local flashRadius = 228 / math.max(camera.zoom, 0.35)
        if flashlightEnabled then
            local fx, fy = (wx - camera.x) / flashRadius, (wy - camera.y) / flashRadius
            local fall = math.max(0, 1 - math.sqrt(fx * fx + fy * fy))
            coolLight += 0.78 * fall * fall
        end
        for _, source in ipairs(buildingTextures.__activeLights or {}) do
            local dx, dy = wx - source.x, wy - source.y
            if source.spot then
                local along = dx * source.dx + dy * source.dy
                local across = math.abs(dx * source.dy - dy * source.dx)
                local spread = TILE * 1.25 + math.max(0, along) * 0.48
                if along > 0 and along < source.radius and across < spread then
                    local fall = (1 - along / source.radius) * (1 - across / spread)
                    coolLight += source.strength * fall * fall
                end
            else
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist < source.radius then
                    local fall = 1 - dist / source.radius
                    warmLight += source.strength * fall * fall
                end
            end
        end
        local brightness = clamp(1 - sceneNight * 0.89 + sceneNight * (warmLight + coolLight), 0.07, 1)
        local rr = math.floor(clamp(255 * brightness + sceneNight * (warmLight * 30 + coolLight * 5), 0, 255))
        local gg = math.floor(clamp(255 * brightness + sceneNight * (warmLight * 15 + coolLight * 18), 0, 255))
        local bb = math.floor(clamp(255 * brightness + sceneNight * (coolLight * 36 - warmLight * 8), 0, 255))
        spriteTint = rr * 16777216 + gg * 65536 + bb * 256 + 255
    end

    if texture then
        gfx.sprite(texture, x, y, pixelW, pixelH, spriteTint)
    elseif machine ~= "pipe" then
        -- Procedural fallback art is reserved for definitions without real sprite assets.
        gfx.rrect(x + 2, y + 4, pixelW - 4, pixelH - 4, 6, 0x13251d99)
        gfx.rrect(x + 2, y + 1, pixelW - 4, pixelH - 4, 6, d.color)
        gfx.rrect(x + 5, y + 4, pixelW - 10, 5, 2, 0xffffff38)
        local cx, cy = x + pixelW * 0.5, y + pixelH * 0.5
        gfx.circle(cx, cy, math.min(pixelW, pixelH) * 0.22, 0x9bb4baff)
        if camera.zoom > 0.62 then
            drawText(d.short, x + 5, y + pixelH - 12, if pixelW >= 90 then 8 else 6, 0xf0f6ecdd)
        end
    end

    -- Pipe sprites are indexed by the live four-way connection mask, so corners,
    -- straights, tees and crosses are individual pixel-art tiles rather than line overlays.
    if machine == "pipe" then
        local channel = d.channel or "item"
        local mask = 0
        for side = 0, 3 do
            local dx, dy = directionDelta(side)
            local nx, ny = b.gx + dx, b.gy + dy
            local neighbor = atTile(nx, ny)
            local connected = false
            if neighbor then
                connected = (portAt(b, b.gx, b.gy, "output", side, nil, channel)
                    and portAt(neighbor, nx, ny, "input", (side + 2) % 4, nil, channel))
                    or (portAt(b, b.gx, b.gy, "input", side, nil, channel)
                    and portAt(neighbor, nx, ny, "output", (side + 2) % 4, nil, channel))
            end
            if connected then mask += 2 ^ side end
        end
        local pipeTexture = buildingTextures["__pipe_" .. channel .. "_" .. tostring(mask)]
        if pipeTexture then
            gfx.sprite(pipeTexture, x, y, pixelW, pixelH, spriteTint)
            if (d.tier or 1) >= 2 and detailed then
                gfx.ring(x + TILE * 0.5, y + TILE * 0.5, 5.2, 1, 0xd5e8c899)
            end
        else
            local pipeColor = if channel == "fluid" then 0x69c0d8ff else 0xb48a63ff
            local cx, cy = x + TILE * 0.5, y + TILE * 0.5
            for side = 0, 3 do
                if math.floor(mask / (2 ^ side)) % 2 == 1 then
                    local dx, dy = directionDelta(side)
                    gfx.line(cx, cy, cx + dx * 8, cy + dy * 8, 6, 0x242b2aff)
                    gfx.line(cx, cy, cx + dx * 8, cy + dy * 8, 3.5, pipeColor)
                end
            end
            gfx.circle(cx, cy, 4.2, 0x242b2aff)
            gfx.circle(cx, cy, 2.6, pipeColor)
        end
    elseif machine == "light" and not texture then
        gfx.circle(x + TILE * 0.5, y + TILE * 0.5, 4.5, 0x2b302cff)
        gfx.circle(x + TILE * 0.5, y + TILE * 0.5, 2.5, d.lightColor or 0xffd18aff)
        gfx.line(x + TILE * 0.5, y + 3, x + TILE * 0.5, y + TILE - 3, 2, 0xc5b88cff)
    elseif machine == "pole" and not texture then
        gfx.rect(x + 7, y + 4, 2, 11, 0x5b4935ff)
        gfx.line(x + 3, y + 6, x + 13, y + 6, 2, 0xd9bd86ff)
        gfx.circle(x + 8, y + 6, 2.0, 0xe7c77bff)
    elseif machine == "producer" and b.type == "coal_extractor" and detailed and not texture then
        gfx.rrect(x + 8, y + 10, pixelW - 16, pixelH - 18, 4, 0x51473dff)
        gfx.rect(x + 12, y + 13, pixelW - 24, 4, 0xc18a56ff)
        gfx.circle(x + pixelW * 0.5, y + pixelH * 0.56, 6, 0x302d2aff)
        gfx.circle(x + pixelW * 0.5, y + pixelH * 0.56, 3.5, 0x8e8170ff)
    elseif machine == "seller" and detailed and not texture then
        gfx.rrect(x + 8, y + 13, pixelW - 16, pixelH - 22, 4, 0x273b36ff)
        gfx.rrect(x + 11, y + 9, pixelW - 22, 13, 3, 0xd4ddd0ff)
        gfx.rect(x + 14, y + 12, 7, 6, 0x79a6a4ff)
        gfx.circle(x + 14, y + pixelH - 7, 3.2, 0x202b2aff)
        gfx.circle(x + pixelW - 14, y + pixelH - 7, 3.2, 0x202b2aff)
    elseif machine == "lab" and detailed and not texture then
        gfx.circle(x + pixelW * 0.5, y + pixelH * 0.46, 7, 0x373c64ff)
        gfx.circle(x + pixelW * 0.5, y + pixelH * 0.46, 4, 0xa9a6eeff)
        gfx.ring(x + pixelW * 0.5, y + pixelH * 0.46, 9, 1.2, 0xc8c5ffff)
    end

    -- live details drawn over the sprite
    if machine == "belt" and detailed and ratio > 0 then
        -- moving slats: they scroll along the belt direction at the real item speed
        local dx, dy = directionVector(b.dir)
        local phase = (b.anim or 0) % 5
        local slat = if b.type == "fast_belt" then 0x6fd3e255 else 0x9fb6b24a
        for k = 0, 3 do
            local t = k * 5 + phase
            if t > 0.5 and t < TILE - 0.5 then
                local along = if (dx > 0 or dy > 0) then t else (TILE - t)
                if dx ~= 0 then
                    gfx.line(x + along, y + 4, x + along, y + TILE - 4, 1, slat)
                else
                    gfx.line(x + 4, y + along, x + TILE - 4, y + along, 1, slat)
                end
            end
        end
    elseif machine == "battery" then
        local capacity = power.storageJ or 1
        local charge = clamp((b.energyJ or 0) / capacity, 0, 1)
        local fill = if charge > 0.5 then 0x7fe3a8ff elseif charge > 0.2 then 0xf2c76aff else 0xff8a68ff
        local g = d.gauge or { x = 7, y = 12, w = pixelW - 14, h = 10 }
        if charge > 0.01 then
            gfx.rect(x + g.x, y + g.y, g.w * charge, g.h, fill)
            gfx.rect(x + g.x, y + g.y, g.w * charge, 2, 0xffffff55)
        end
    elseif machine == "generator" and detailed then
        if power.wind then
            local hubX, hubY = x + pixelW * 0.5, y + pixelH * 0.5
            local angle = clock * (0.9 + powerOutputFor(b, 0) / 900)
            for blade = 0, 2 do
                local a = angle + blade * math.pi * 2 / 3
                gfx.line(hubX, hubY, hubX + math.cos(a) * 9, hubY + math.sin(a) * 9, 2.2, 0xd8dfd8ff)
            end
            gfx.circle(hubX, hubY, 2.6, 0x4d5d5aff)
        else
            for i = 0, 2 do
                local ph = (clock * 0.32 + i / 3) % 1
                local sx = x + pixelW * 0.5 + math.sin(clock * 0.9 + i * 2.1) * 3 * ph
                local sy = y + pixelH * 0.4 - ph * pixelH * 0.8
                gfx.circle(sx, sy, 2.5 + ph * 5.5, withAlpha(0xf4f7f2ff, (1 - ph) * 0.34))
            end
        end
    elseif machine == "recipe" and (b.timer or 0) > 0 and ratio > 0.1 and detailed
        and (b.type == "smelter" or b.type == "foundry" or b.type == "smelter_mk2" or b.type == "boiler" or b.type == "water_heater") then
        local pulse = 0.55 + 0.45 * math.sin(clock * 9 + b.id)
        local glow = if b.type == "boiler" then 0xffa04aff else 0xffa43aff
        gfx.circle(x + pixelW * 0.5, y + pixelH * 0.5, math.min(pixelW, pixelH) * 0.42,
            withAlpha(glow, 0.16 + 0.12 * pulse))
    elseif machine == "steam_turbine" and detailed then
        local hubX, hubY = x + pixelW * 0.52, y + pixelH * 0.48
        local running = (b.steamBuffer or 0) > 0.05
        local spin = clock * (running and 7 or 0.7)
        for blade = 0, 3 do
            local a = spin + blade * math.pi * 0.5
            gfx.line(hubX, hubY, hubX + math.cos(a) * 8, hubY + math.sin(a) * 8, 2,
                running and 0xa8e5dcff or 0x789394aa)
        end
        gfx.circle(hubX, hubY, 2.8, 0x203c40ff)
    end

    -- unpowered machines look dim; fully dead ones are clearly "off"
    if ratio < 0.99 and (power.demandW or 0) > 0 then
        gfx.rect(x, y, pixelW, pixelH, withAlpha(0x0a1410ff, (1 - ratio) * 0.5))
    end

    if (power.demandW or 0) > 0 or power.generateW or power.storageJ then
        local statusColor = if (power.demandW or 0) > 0 and ratio < 0.99 then 0xff805fff else 0x83dfb2ff
        gfx.circle(x + pixelW - 4, y + 4, 3.1, 0x142018ff)
        gfx.circle(x + pixelW - 4, y + 4, 2.0, statusColor)
    end
    if selectedBuilding == b.id or currentTool == "wire" then drawPortMarkers(b) end

    if selectedBuilding == b.id then
        local pulse = 0.65 + 0.35 * math.sin(clock * 5)
        local c = withAlpha(0xffe49aff, pulse)
        gfx.line(x + 1, y + 1, x + pixelW - 1, y + 1, 2, c)
        gfx.line(x + 1, y + pixelH - 1, x + pixelW - 1, y + pixelH - 1, 2, c)
        gfx.line(x + 1, y + 1, x + 1, y + pixelH - 1, 2, c)
        gfx.line(x + pixelW - 1, y + 1, x + pixelW - 1, y + pixelH - 1, 2, c)
    end
end

local function drawItemShape(kind, x, y)
    gfx.circle(x + 1, y + 2, 4, 0x07140e55)
    if kind == "ore" then
        gfx.circle(x - 1.2, y + 0.6, 3.1, 0x6a4a2cff)
        gfx.circle(x + 1.6, y - 0.4, 3.0, 0x6a4a2cff)
        gfx.circle(x - 1.2, y + 0.3, 2.3, 0xc78b4aff)
        gfx.circle(x + 1.6, y - 0.7, 2.2, 0xd9a05fff)
        gfx.circle(x - 0.4, y - 1.2, 0.9, 0xffe0aa99)
    elseif kind == "plate" then
        gfx.rrect(x - 4.5, y - 3, 9, 6, 1.5, 0x4a5658ff)
        gfx.rrect(x - 3.8, y - 2.4, 7.6, 4.8, 1, 0xc3cfcdff)
        gfx.rect(x - 3, y - 2, 6, 1, 0xffffffaa)
    elseif kind == "gear" then
        gfx.circle(x, y, 4.2, 0x6b4f1fff)
        gfx.circle(x, y, 3.2, 0xf0c04aff)
        gfx.circle(x, y, 1.3, 0x6b4f1fff)
        gfx.ring(x, y, 3.8, 1, 0xffe08a99)
    elseif kind == "slag" then
        gfx.circle(x, y, 3.6, 0x2e2a28ff)
        gfx.circle(x - 0.6, y - 0.6, 2.6, 0x77706cff)
        gfx.circle(x - 1.2, y - 1.2, 0.9, 0xb0a8a2aa)
    elseif kind == "cold_water" or kind == "water" then
        gfx.circle(x, y, 3.8, 0x2c6c9aff)
        gfx.circle(x - 0.7, y - 1.0, 1.4, 0xbceeffff)
    elseif kind == "hot_water" then
        gfx.circle(x, y, 3.8, 0xb86b35ff)
        gfx.circle(x - 0.7, y - 1.0, 1.4, 0xffd59aff)
        gfx.line(x - 2, y - 4, x - 1, y - 6, 1, 0xffc27aff)
        gfx.line(x + 1, y - 4, x + 2, y - 6, 1, 0xffc27aff)
    elseif kind == "steam" then
        gfx.circle(x - 2, y + 1, 2.4, 0xb8d7d4dd)
        gfx.circle(x + 1.4, y - 1.2, 2.8, 0xe4f4edee)
        gfx.circle(x + 3, y + 2, 1.8, 0x94b9b2dd)
    else
        gfx.circle(x, y, 3.6, 0x6d4d1aff)
        gfx.circle(x, y, 2.6, 0xe2bd55ff)
    end
end

local function drawItems()
    for _, item in ipairs(items) do
        local carrier = atTile(item.gx, item.gy)
        local hiddenInPipe = carrier and def(carrier.type).machine == "pipe"
        if not hiddenInPipe then
            local dx, dy = directionVector(item.dir)
            local x = (item.gx + 0.5 + dx * item.progress) * TILE
            local y = (item.gy + 0.5 + dy * item.progress) * TILE
            drawItemShape(item.kind, x, y)
        end
    end
end

-- The tapped tile sits at the middle of the footprint, so big buildings land where you tap.
local function pendingOrigin(tx, ty)
    local w, h = footprintSize(selectedBuild, buildRotation)
    return tx - math.floor((w - 1) / 2), ty - math.floor((h - 1) / 2), w, h
end

local function confirmPlacement()
    if not (pendingPlace and selectedBuild) then return end
    local gx, gy = pendingOrigin(pendingPlace.tx, pendingPlace.ty)
    if placeBuilding(selectedBuild, gx, gy) then pendingPlace = nil end
end

local function isPipeBuildSelected()
    return currentTool == "build" and selectedBuild ~= nil and def(selectedBuild).machine == "pipe"
end

local function autoPlacePipeTile(gx, gy)
    local occupant = atTile(gx, gy)
    if occupant then return occupant.type == selectedBuild end
    if countInventory(selectedBuild) <= 0 then return false end
    local valid = canPlaceBuilding(selectedBuild, gx, gy, 0)
    if not valid then return false end
    inventory[selectedBuild] -= 1
    addBuilding(selectedBuild, gx, gy, 0, 1)
    return true
end

local function autoPlacePipeLine(x0, y0, x1, y1)
    local x, y = x0, y0
    local sx = if x < x1 then 1 else -1
    while x ~= x1 do
        x += sx
        if not autoPlacePipeTile(x, y) then
            say(countInventory(selectedBuild) <= 0 and "Pipe inventory empty. Buy more in SHOP." or "Pipe run stopped at an occupied tile.", "error")
            return false
        end
    end
    local sy = if y < y1 then 1 else -1
    while y ~= y1 do
        y += sy
        if not autoPlacePipeTile(x, y) then
            say(countInventory(selectedBuild) <= 0 and "Pipe inventory empty. Buy more in SHOP." or "Pipe run stopped at an occupied tile.", "error")
            return false
        end
    end
    return true
end

local function drawPlacementGhost()
    if not (currentTool == "build" and selectedBuild and countInventory(selectedBuild) > 0) then return end
    local gx, gy, ghostWidth, ghostHeight
    local previewing = pendingPlace ~= nil
    if previewing then
        gx, gy, ghostWidth, ghostHeight = pendingOrigin(pendingPlace.tx, pendingPlace.ty)
    elseif gesture and not gesture.moved then
        local px, py = worldPoint(gesture.lastX, gesture.lastY)
        gx, gy, ghostWidth, ghostHeight = pendingOrigin(math.floor(px / TILE), math.floor(py / TILE))
    else
        return
    end
    local valid = canPlaceBuilding(selectedBuild, gx, gy, buildRotation)
    local fillA = previewing and 0x50 or 0x30
    local ghostColor = (valid and 0x79dca100 or 0xe75d5d00) + fillA
    local pulse = previewing and (0.7 + 0.3 * math.sin(clock * 6)) or 0.6
    local edge = withAlpha(valid and 0xa9f2b8ff or 0xff8a82ff, pulse)
    local previewTexture = getBuildingTexture(selectedBuild, buildRotation)
    if previewTexture then
        gfx.sprite(previewTexture, gx * TILE, gy * TILE, ghostWidth * TILE, ghostHeight * TILE, previewing and 0xe8ffffff or 0xa0ffffff)
    end
    gfx.rrect(gx * TILE, gy * TILE, ghostWidth * TILE, ghostHeight * TILE, 3, ghostColor)
    local x0, y0, x1, y1 = gx * TILE, gy * TILE, (gx + ghostWidth) * TILE, (gy + ghostHeight) * TILE
    local lw = previewing and 2 or 1.2
    gfx.line(x0, y0, x1, y0, lw, edge)
    gfx.line(x0, y1, x1, y1, lw, edge)
    gfx.line(x0, y0, x0, y1, lw, edge)
    gfx.line(x1, y0, x1, y1, lw, edge)
    if camera.zoom > 0.45 and def(selectedBuild).machine ~= "pipe" then
        drawPortMarkers({ type = selectedBuild, gx = gx, gy = gy, dir = buildRotation })
    end
end

local function drawPipeDragPreview()
    if not (gesture and gesture.dragStarted and gesture.dragPipe and isPipeBuildSelected()) then return end
    local sx, sy = tileAtScreen(gesture.x, gesture.y)
    local ex, ey = tileAtScreen(gesture.lastX, gesture.lastY)
    local startX, startY = (sx + 0.5) * TILE, (sy + 0.5) * TILE
    local cornerX, endX, endY = (ex + 0.5) * TILE, (ex + 0.5) * TILE, (ey + 0.5) * TILE
    local color = if def(selectedBuild).channel == "fluid" then 0x69c0d8ff else 0xb48a63ff
    local previewColor = withAlpha(color, 0.52)
    gfx.line(startX, startY, cornerX, startY, 8, 0x17231f88)
    gfx.line(cornerX, startY, endX, endY, 8, 0x17231f88)
    gfx.line(startX, startY, cornerX, startY, 4, previewColor)
    gfx.line(cornerX, startY, endX, endY, 4, previewColor)
    gfx.circle(startX, startY, 5, previewColor)
    gfx.circle(endX, endY, 5, previewColor)
end

local function drawGameWorld()
    -- Prepare only nearby lamps once per frame. Terrain and building sprites sample
    -- these world-space sources directly, so lighting follows the map and camera.
    local halfW, halfH = W / camera.zoom * 0.5, H / camera.zoom * 0.5
    local viewLeft, viewTop = camera.x - halfW, camera.y - halfH
    local viewRight, viewBottom = camera.x + halfW, camera.y + halfH
    buildingTextures.__activeLights = {}
    for _, building in ipairs(buildings) do
        local definition = def(building.type)
        if definition.machine == "light" then
            local wx, wy = buildingCenter(building)
            local radius = (definition.lightRadius or 5) * TILE * 1.55
            if wx + radius > viewLeft and wx - radius < viewRight
                and wy + radius > viewTop and wy - radius < viewBottom then
                local dx, dy = directionDelta(building.dir or 0)
                buildingTextures.__activeLights[#buildingTextures.__activeLights + 1] = {
                    x = wx, y = wy, radius = radius,
                    strength = if building.type == "floodlight" then 1.12 else 0.94,
                    spot = building.type == "floodlight", dx = dx, dy = dy,
                }
            end
        end
    end
    gfx.camera(camera.x, camera.y, camera.zoom)
    local left, top = camera.x - halfW, camera.y - halfH
    drawTerrain(camera.x, camera.y, camera.zoom)
    for _, b in ipairs(buildings) do drawBuildingShadow(b) end
    for _, b in ipairs(buildings) do drawBuilding(b) end
    drawWireNetwork()
    drawItems()
    drawPlacementGhost()
    drawPipeDragPreview()
    if wireStart then
        for _, b in ipairs(buildings) do
            if b.id == wireStart then
                local wx, wy = buildingCenter(b)
                local reach = (def(b.type).power or {}).wireReach or 6
                gfx.ring(wx, wy, reach * TILE, 1.2, 0xffd08a55)
                gfx.ring(wx, wy, 11 + math.sin(clock * 6) * 1.5, 2, 0xffe18aff)
            end
        end
    end
    drawCloudShadows(left, top, camera.x + halfW, camera.y + halfH)
    gfx.camera_reset()
    -- Night is handled by the terrain/building tint pass, not a full-screen overlay.
    -- The flashlight and placed lights therefore brighten the map itself.
end

-- ============================================================================
-- HUD
-- ============================================================================
local function drawTopHud()
    blockUI(0, 0, UI.w, HUD_H + 2)
    gfx.rect(0, 0, UI.w, HUD_H, 0x0f201bf6)
    gfx.rect(0, HUD_H, UI.w, 2, 0x050d0b55)
    gfx.rect(0, HUD_H - 1, UI.w, 1, 0x4c7a63ff)

    local pills = {}
    local function pill(w, draw) pills[#pills + 1] = { w = w, draw = draw } end

    local moneyText = "$ " .. commas(money)
    pill(textW(moneyText, 13) + 18, function(x)
        drawText(moneyText, x + 9, 9, 13, PAL.gold)
    end)
    local rpText = "RP " .. commas(rp)
    pill(textW(rpText, 13) + 18, function(x)
        drawText(rpText, x + 9, 9, 13, PAL.purple)
    end)
    local served, demand, gen = powerSummary.servedW, powerSummary.demandW, powerSummary.generationW
    local gridText = formatPower(served) .. " / " .. formatPower(demand)
    pill(textW("GRID", 9) + textW(gridText, 10) + 70, function(x)
        local ratio = if demand > 0 then clamp(served / demand, 0, 1) else (gen > 0 and 1 or 0)
        local color = if demand <= 0 then PAL.dim elseif ratio >= 0.99 then PAL.good elseif ratio > 0.6 then PAL.warn else PAL.bad
        drawText("GRID", x + 9, 11, 9, PAL.muted)
        drawText(gridText, x + 15 + textW("GRID", 9), 10, 10, PAL.text)
        local bx = x + 15 + textW("GRID", 9) + textW(gridText, 10) + 8
        gfx.rrect(bx, 13, 40, 7, 3, 0x0b1713ff)
        if ratio > 0 then gfx.rrect(bx, 13, math.max(4, 40 * ratio), 7, 3, color) end
    end)
    local sun = solarFactor()
    local sunText = math.floor(sun * 100) .. "%"
    pill(textW(sunText, 10) + 36, function(x)
        local isDay = sun > 0.3
        gfx.circle(x + 15, 17, 6, isDay and 0xf6d36aff or 0xc9d6f2ff)
        if not isDay then gfx.circle(x + 17.5, 15.5, 5, 0x1b362eff) end
        drawText(sunText, x + 26, 11, 10, PAL.text)
    end)

    local gap, total = 8, 0
    for _, p in ipairs(pills) do total += p.w + gap end
    local title = "FACTORY FRONTIER"
    local titleW = textW(title, 12)
    local showTitle = UI.w - 20 - total >= titleW + 18
    local x = 10
    if showTitle then
        drawText(title, x, 11, 12, 0xd7ebd4ff)
        x += titleW + 18
    end
    for _, p in ipairs(pills) do
        gfx.rrect(x, 6, p.w, 22, 6, 0x1c382fff)
        gfx.rect(x + 3, 6, p.w - 6, 1, 0xffffff18)
        p.draw(x)
        x += p.w + gap
    end
end

local function drawBottomTools()
    local labels = {
        { "BUILD", "build" }, { "DELETE", "delete" }, { "WIRE", "wire" },
        { "EDIT", "edit" }, { "INSPECT", "inspect" }, { "GRID", "power" },
        { "SHOP", "shop" }, { "RESEARCH", "research" }, { "SAVES", "saves" }, { "MENU", "menu" },
    }
    local top = UI.h - BAR_H
    blockUI(0, top - 2, UI.w, BAR_H + 2)
    gfx.rect(0, top, UI.w, BAR_H, 0x0f201bf6)
    gfx.rect(0, top, UI.w, 1, 0x4c7a63ff)
    local margin, gap = 8, 4
    local bw = (UI.w - margin * 2 - gap * (#labels - 1)) / #labels
    local y, h = top + 6, BAR_H - 12
    for i, entry in ipairs(labels) do
        local actionName = entry[2]
        local x = margin + (i - 1) * (bw + gap)
        local isTool = actionName == currentTool
        button(x, y, bw, h, entry[1], function()
            sfx("ui_click", { volume = 0.3, bus = "ui" })
            if actionName == "power" then
                returnScreen = "game"
                screen = "power"
            elseif actionName == "shop" then
                shopPage = 1
                screen = "shop"
            elseif actionName == "research" then
                researchPage = 1
                screen = "research"
            elseif actionName == "saves" then
                refreshSlots()
                returnScreen = "game"
                savePurpose = "save"
                saveName = "Factory " .. tostring(#slots + 1)
                selectedSave = 1
                savePage = 1
                nameKeyboard = true
                shiftFlip = false
                screen = "saves"
            elseif actionName == "menu" then
                saveFactory("Autosave", true)
                screen = "menu"
            else
                currentTool = actionName
                selectedBuilding = nil
                pendingPlace = nil
                wireStart = nil
                moveBuildingId = nil
                if actionName == "build" then
                    buildInventoryPage = 1
                    for _, d in ipairs(BUILDINGS) do
                        if not d.hidden and isUnlocked(d) and countInventory(d.id) > 0 then selectedBuild = d.id break end
                    end
                end
            end
        end, isTool and PAL.btnOn or 0x2d493eff, false, 10)
    end
end

local function drawZoomControls()
    local y = UI.h - BAR_H - 8 - 28
    local x = UI.w - 8 - (34 + 34 + 42 + 8)
    button(x, y, 34, 28, "-", function() camera.zoom = math.max(0.35, camera.zoom / 1.18); clampCamera() end, 0x3d6050ff, false, 14)
    button(x + 38, y, 34, 28, "+", function() camera.zoom = math.min(2.6, camera.zoom * 1.18); clampCamera() end, 0x3d6050ff, false, 14)
    button(x + 76, y, 42, 28, "1:1", function() camera.zoom = 1; clampCamera() end, 0x34544aff, false, 10)
    return y
end

local function drawToolDrawer(hintTop)
    if currentTool ~= "build" then return end
    local owned = {}
    for _, definition in ipairs(BUILDINGS) do
        if not definition.hidden and isUnlocked(definition) and countInventory(definition.id) > 0 then
            owned[#owned + 1] = definition
        end
    end
    local x, y, w = 8, HUD_H + 8, 204
    local rowH, header, footer = 32, 26, 62
    local avail = hintTop - 6 - y
    local perPage = clamp(math.floor((avail - header - footer) / rowH), 1, 6)
    local pageCount = math.max(1, math.ceil(#owned / perPage))
    buildInventoryPage = clamp(buildInventoryPage, 1, pageCount)
    local rows = math.max(#owned == 0 and 2 or 0, math.min(perPage, #owned - (buildInventoryPage - 1) * perPage))
    local h = header + rows * rowH + footer
    panel(x, y, w, h)
    drawText("BUILD INVENTORY", x + 12, y + 9, 10, PAL.text)
    button(x + w - 62, y + 4, 54, 18, "QUICK", function()
        quickPlace = not quickPlace
        pendingPlace = nil
        say(quickPlace and "Quick place ON: one tap places the building." or "Quick place OFF: tap to preview, tap again to place.")
    end, quickPlace and 0x6a9460ff or 0x2c4a3fff, false, 9)
    if #owned == 0 then
        drawText("Empty site", x + 12, y + header + 6, 11, PAL.gold)
        drawFit("Open SHOP to buy your first", x + 12, y + header + 24, w - 24, 10, PAL.muted, 9)
        drawFit("generator and machines.", x + 12, y + header + 37, w - 24, 10, PAL.muted, 9)
    end
    local first = (buildInventoryPage - 1) * perPage + 1
    for index = first, math.min(#owned, first + perPage - 1) do
        local definition = owned[index]
        local buildingID, buildingName = definition.id, definition.name
        local by = y + header + (index - first) * rowH
        local active = selectedBuild == buildingID
        button(x + 6, by, w - 12, rowH - 4, "", function()
            selectedBuild = buildingID
            selectedBuilding = nil
            say(buildingName .. " selected (" .. sizeLabel(definition, buildRotation) .. ")")
        end, active and 0x5c8559ff or 0x2c4a3fff)
        drawBuildingIcon(definition, x + 10, by + 2, 24)
        local countText = "x" .. countInventory(buildingID)
        drawRight(countText, x + w - 14, by + 4, 11, PAL.gold)
        local nameMax = w - 12 - 38 - textW(countText, 11) - 16
        drawFit(buildingName, x + 40, by + 3, nameMax, 11, 0xf2f7efff, 9)
        drawText(sizeLabel(definition, buildRotation) .. "  " .. portCount(definition, "input") .. " in / "
            .. portCount(definition, "output") .. " out", x + 40, by + 16, 9, PAL.muted)
    end
    local cy = y + header + rows * rowH + 2
    button(x + 6, cy, 106, 26, "ROTATE", function()
        buildRotation = (buildRotation + 1) % 4
        say("Facing " .. ({ "East", "South", "West", "North" })[buildRotation + 1]
            .. " / " .. sizeLabel(def(selectedBuild), buildRotation))
    end, 0x58705aff)
    button(x + 118, cy, 38, 26, "<", function() buildInventoryPage = math.max(1, buildInventoryPage - 1) end, PAL.btn, buildInventoryPage <= 1)
    button(x + 160, cy, 38, 26, ">", function() buildInventoryPage = math.min(pageCount, buildInventoryPage + 1) end, PAL.btn, buildInventoryPage >= pageCount)
    drawText("Page " .. buildInventoryPage .. "/" .. pageCount, x + 12, cy + 32, 9, PAL.muted)
    gfx.circle(x + 92, cy + 37, 3, 0x65d8caff)
    drawText("in", x + 98, cy + 32, 9, PAL.muted)
    gfx.circle(x + 126, cy + 37, 3, 0xffb36aff)
    drawText("out", x + 132, cy + 32, 9, PAL.muted)
    drawText(({ "E", "S", "W", "N" })[buildRotation + 1], x + w - 24, cy + 32, 9, PAL.gold)
end

local function findSelected()
    if not selectedBuilding then return nil end
    for _, b in ipairs(buildings) do if b.id == selectedBuilding then return b end end
    selectedBuilding = nil
    return nil
end

local function rotateSelected(amount)
    local b = findSelected()
    if not b then return end
    local nextDirection = (b.dir + amount) % 4
    local valid = canPlaceBuilding(b.type, b.gx, b.gy, nextDirection, b.id)
    if not valid then say("Cannot rotate: the new footprint is blocked.", "error") return end
    b.dir = nextDirection
    rebuildLookup()
    say("Direction: " .. ({ "East", "South", "West", "North" })[b.dir + 1]
        .. " / " .. sizeLabel(def(b.type), b.dir))
end

local function upgradeSelected()
    local b = findSelected()
    if not b then return end
    if b.level >= 3 then say("Maximum upgrade level reached.", "error") return end
    local cost = math.floor(def(b.type).cost * (0.62 + b.level * 0.48))
    if money < cost then say("Not enough Money.", "error") return end
    money -= cost
    b.level += 1
    sfx("upgrade", { volume = 0.5 })
    say(def(b.type).name .. " upgraded to level " .. b.level, "quiet")
end

function game.drawTemperatureMeter(x, y, width, temperatureC)
    local temp = temperatureC or THERMAL.ambientTempC
    local fill = clamp(temp / 150, 0, 1)
    local color = if temp < 40 then 0x5bb9d5ff elseif temp < 90 then 0xe5b45fff else 0xee795aff
    drawText(string.format("TEMP  %.0f C", temp), x, y, 9, color)
    gfx.rrect(x, y + 11, width, 6, 3, 0x091a18ff)
    if fill > 0 then
        gfx.rrect(x + 1, y + 12, math.max(2, (width - 2) * fill), 4, 2, color)
        gfx.rect(x + 2, y + 12, math.max(1, (width - 4) * fill), 1, 0xffffff55)
    end
end

local function drawInspector(zoomTop)
    local b = findSelected()
    if not b or (currentTool ~= "inspect" and currentTool ~= "edit") then return end
    local definition = def(b.type)
    local w = 236
    local x, y = UI.w - w - 8, HUD_H + 8
    local avail = zoomTop - 8 - y
    local isRecipe = definition.machine == "recipe"
    local isPipe, isTank = definition.machine == "pipe", definition.machine == "fluid_tank"
    local isFluidPipe = isPipe and (definition.channel or "item") == "fluid"
    local isTurbine = definition.machine == "steam_turbine"
    local isThermalRecipe = isRecipe and (b.type == "boiler" or b.type == "water_heater")
    local thermalInfo = isFluidPipe or isTank or isTurbine or isThermalRecipe
    local thermalExtra = if isTurbine then 39 elseif thermalInfo then 24 else 0
    local fixedH = 76 + 15 + 4 + (isRecipe and 28 or 0) + ((isPipe or isTank) and 16 or 0)
        + thermalExtra + 18 + 8 + 62 -- header, ports, contents, thermal meter, power, buttons
    local totalPorts = #(definition.ports or {})
    local shownPorts = math.min(totalPorts, clamp(math.floor((avail - fixedH - 13) / 13), 0, 6))
    local h = math.min(avail, fixedH + shownPorts * 13 + (totalPorts > shownPorts and 13 or 0))
    panel(x, y, w, h)
    local ix, iw = x + 12, w - 24
    drawText(currentTool == "edit" and "EDIT BUILDING" or "INSPECTOR", ix, y + 9, 10, PAL.muted)
    drawFit(definition.name, ix, y + 24, iw, 14, PAL.gold, 10)
    drawText("Tile " .. b.gx .. ", " .. b.gy .. "   " .. sizeLabel(definition, b.dir), ix, y + 44, 10, PAL.text)
    drawFit("Facing " .. ({ "East", "South", "West", "North" })[b.dir + 1] .. "   Level " .. b.level .. "/3   Made " .. tostring(b.produced or 0),
        ix, y + 58, iw, 10, PAL.muted, 9)
    local cursor = y + 76
    drawText("PORTS  " .. portCount(definition, "input") .. " in / " .. portCount(definition, "output") .. " out", ix, cursor, 10, PAL.cyan)
    cursor += 15
    for i = 1, shownPorts do
        local port = orientedPort(b, definition.ports[i])
        local sideName = ({ "E", "S", "W", "N" })[port.side + 1]
        local isIn = port.role == "input"
        local accepts = port.source.accepts and table.concat(port.source.accepts, "/") or "any"
        gfx.circle(ix + 3, cursor + 5, 2.6, isIn and 0x65d8caff or 0xffb36aff)
        drawFit(port.id .. "  " .. accepts .. "  " .. sideName, ix + 11, cursor, iw - 11, 10, isIn and 0x9fe6dcff or 0xffcfa0ff, 9)
        cursor += 13
    end
    if totalPorts > shownPorts then
        drawText("+ " .. (totalPorts - shownPorts) .. " more ports", ix + 11, cursor, 9, PAL.muted)
        cursor += 13
    end
    if isPipe then
        local channel = definition.channel or "item"
        local contents = {}
        local temperatureTotal, fluidCount = 0, 0
        for _, packet in ipairs(items) do
            if packet.gx == b.gx and packet.gy == b.gy and (packet.channel or "item") == channel then
                contents[packet.kind] = (contents[packet.kind] or 0) + 1
                if channel == "fluid" then
                    temperatureTotal += THERMAL.temperature(packet)
                    fluidCount += 1
                end
            end
        end
        local parts = {}
        for kind, amount in pairs(contents) do parts[#parts + 1] = itemName(kind) .. " x" .. amount end
        table.sort(parts)
        drawFit("Flow inside: " .. (#parts > 0 and table.concat(parts, ", ") or "empty"), ix, cursor, iw, 10,
            channel == "fluid" and 0x85d8eaff or 0xd3ad82ff, 9)
        cursor += 16
        if isFluidPipe then
            game.drawTemperatureMeter(ix, cursor, iw, fluidCount > 0 and temperatureTotal / fluidCount or THERMAL.ambientTempC)
            cursor += 24
        end
    elseif isTank then
        drawFit("Stored fluid: " .. math.floor(b.fluidAmount or 0) .. " / " .. (definition.fluidCapacity or 200), ix, cursor, iw, 10, 0x85d8eaff, 9)
        cursor += 16
        game.drawTemperatureMeter(ix, cursor, iw, b.fluidTempC or THERMAL.ambientTempC)
        cursor += 24
    elseif isTurbine then
        local capacity = (definition.power or {}).steamCapacity or 3
        drawFit(string.format("Steam buffer: %.1f / %d units", b.steamBuffer or 0, capacity), ix, cursor, iw, 10, 0x85d8eaff, 9)
        cursor += 16
        game.drawTemperatureMeter(ix, cursor, iw, b.steamTempC or THERMAL.ambientTempC)
        cursor += 24
    end
    cursor += 4
    if isRecipe then
        local parts = {}
        for itemKind, count in pairs(b.buffers or {}) do
            if count > 0 then parts[#parts + 1] = itemKind .. " x" .. count end
        end
        drawFit("Buffer: " .. (#parts > 0 and table.concat(parts, ", ") or "empty"), ix, cursor, iw, 10, 0xd6c6f4ff, 9)
        drawText(string.format("Cycle %.1fs", definition.recipe.seconds or 1), ix, cursor + 13, 10, PAL.muted)
        cursor += 28
    end
    if isThermalRecipe then
        game.drawTemperatureMeter(ix, cursor, iw, b.processTempC or THERMAL.ambientTempC)
        cursor += 24
    end
    local power = definition.power or {}
    if power.wireReach then
        drawFit("Wire reach " .. power.wireReach .. " tiles   " .. (power.wireColors or 1) .. " wire colors", ix, cursor, iw, 11, 0xe9c789ff, 9)
    elseif power.generateW then
        drawFit("Generating " .. formatPower(powerOutputFor(b, 0)), ix, cursor, iw, 11, 0xf4d17dff, 9)
    elseif power.storageJ then
        drawFit(string.format("Stored %.2f / %.2f MJ", (b.energyJ or 0) / 1000000, power.storageJ / 1000000), ix, cursor, iw, 11, PAL.cyan, 9)
    elseif power.demandW then
        local ok = (b.powerRatio or 0) >= 0.99
        drawFit("Load " .. power.demandW .. " W  /  " .. math.floor((b.powerRatio or 0) * 100) .. "% powered", ix, cursor, iw, 11, ok and PAL.cyan or PAL.bad, 9)
    end
    local by = y + h - 62
    button(x + 8, by, (w - 24) / 2, 24, "ROTATE -90", function() rotateSelected(-1) end, 0x4b6256ff, false, 10)
    button(x + 16 + (w - 24) / 2, by, (w - 24) / 2, 24, "ROTATE +90", function() rotateSelected(1) end, 0x4b6256ff, false, 10)
    local cost = math.floor(definition.cost * (0.62 + b.level * 0.48))
    button(x + 8, by + 30, w - 16, 26, b.level >= 3 and "MAX LEVEL" or ("UPGRADE   $" .. cost), function() upgradeSelected() end,
        0x7a6030ff, b.level >= 3 or money < cost)
end

local function drawToastAndHints(zoomTop)
    local hint
    if currentTool == "build" and not pendingPlace and selectedBuild and countInventory(selectedBuild) > 0 and not quickPlace then
        hint = (def(selectedBuild).machine == "pipe" and "Tap to preview, or drag to lay connected pipes" or "Tap the map to preview " .. def(selectedBuild).name)
    elseif currentTool == "wire" then
        hint = wireStart and "WIRE: choose a destination (one-way)" or "WIRE: tap a generator or pole to start"
    elseif currentTool == "edit" and moveBuildingId then
        hint = "MOVE: tap the new top-left tile"
    elseif currentTool == "delete" then
        hint = "DELETE: tap a building to return it to inventory"
    end
    local hintTop = UI.h - BAR_H - 8 - 24
    if hint then
        local hw = textW(hint, 10) + 22
        panel((UI.w - hw) * 0.5, HUD_H + 8, hw, 24, 0x2b3a1ff0, 0x8c8a4cff)
        drawText(hint, (UI.w - hw) * 0.5 + 11, HUD_H + 8 + 7, 10, 0xffe5a0ff)
    end
    if toast.time > 0 then
        local a = clamp(toast.time / 0.35, 0, 1)
        local maxW = math.max(180, UI.w - 2 * 130 - 24)
        local text, size = fitText(toast.text, maxW, 11, 9)
        local tw = textW(text, size)
        local px, py = (UI.w - tw - 28) * 0.5, UI.h - BAR_H - 8 - 30
        panel(px, py, tw + 28, 28, withAlpha(0x14281fff, 0.95 * a), withAlpha(PAL.border, a), true)
        drawText(text, px + 14, py + (28 - lineH(size)) * 0.5, size, withAlpha(0xf5f6ecff, a))
    end
    return hintTop
end

local function drawPlaceBar()
    if not (currentTool == "build" and pendingPlace and selectedBuild) then return end
    local definition = def(selectedBuild)
    local gx, gy = pendingOrigin(pendingPlace.tx, pendingPlace.ty)
    local valid, reason = canPlaceBuilding(selectedBuild, gx, gy, buildRotation)
    local barW = clamp(UI.w - 2 * (8 + 204 + 10), 300, 400)
    local x, y, h = (UI.w - barW) * 0.5, HUD_H + 8, 64
    panel(x, y, barW, h, 0x172a23f8, valid and 0x6a9a70ff or 0xa05a50ff)
    local title = definition.name .. "  " .. sizeLabel(definition, buildRotation) .. "  facing "
        .. ({ "E", "S", "W", "N" })[buildRotation + 1]
    drawFit(title, x + 12, y + 8, barW - 24, 11, PAL.text, 9)
    local status = valid and "Tap the building again, or press PLACE" or
        (reason == "outside map" and "Blocked: outside the map" or "Blocked: tiles are occupied")
    drawFit(status, x + 12, y + 22, barW - 24, 10, valid and PAL.good or PAL.bad, 9)
    local gap = 6
    local bw = (barW - 24 - gap * 2) / 3
    button(x + 12, y + 36, bw, 22, "ROTATE", function()
        buildRotation = (buildRotation + 1) % 4
    end, 0x58705aff, false, 10)
    button(x + 12 + bw + gap, y + 36, bw, 22, "PLACE", function() confirmPlacement() end, 0x4a8660ff, not valid, 10)
    button(x + 12 + (bw + gap) * 2, y + 36, bw, 22, "CANCEL", function() pendingPlace = nil end, 0x80504aff, false, 10)
end

local function drawWorldControls()
    local x = UI.w - 320
    local y = UI.h - BAR_H - 8 - 28
    button(x, y, 142, 24, flashlightEnabled and "FLASHLIGHT  ON" or "FLASHLIGHT  OFF", function()
        flashlightEnabled = not flashlightEnabled
        say(flashlightEnabled and "Camera flashlight enabled." or "Camera flashlight disabled.")
    end, flashlightEnabled and 0x567c63ff or 0x39453fff, false, 9)
    if currentTool == "wire" then
        button(x, y - 28, 142, 24, wireColorIndex == 1 and "WIRE COLOR  AMBER" or "WIRE COLOR  BLUE", function()
            wireColorIndex = wireColorIndex == 1 and 2 or 1
            say("Wire color: " .. (wireColorIndex == 1 and "amber" or "blue"))
        end, wireColorIndex == 1 and 0x8b6744ff or 0x426d91ff, false, 9)
    end
end

function game.drawGame()
    gfx.clear(0x13231dff)
    drawGameWorld()
    gfx.camera(UI.w * 0.5, UI.h * 0.5, UI.s)
    local hintTop = UI.h - BAR_H - 8 - 30
    local zoomTop = UI.h - BAR_H - 8 - 28
    drawTopHud()
    drawWorldControls()
    drawToolDrawer(hintTop)
    drawInspector(zoomTop)
    drawZoomControls()
    drawBottomTools()
    drawToastAndHints(zoomTop)
    drawPlaceBar()
    gfx.camera_reset()
end

-- ============================================================================
-- MENU (a live diorama of the factory on the meadow)
-- ============================================================================
local function drawBackdrop()
    gfx.clear(0x0d1918ff)
    local bands = 10
    for i = 0, bands - 1 do
        local shade = 20 + i * 3
        gfx.rect(0, i * UI.h / bands, UI.w, UI.h / bands + 1, gfx.rgba(shade, shade + 15, shade + 12))
    end
    for i = 1, 26 do
        local x = (i * 137 + 29) % math.max(UI.w, 1)
        local y = (i * 83 + 61) % math.max(UI.h, 1)
        gfx.circle(x, y, 1 + (i % 3), 0x9dd49b18)
    end
end

local DIORAMA = {
    { "coal_extractor", 0, 2 },
    { "item_pipe", 3, 2 }, { "item_pipe", 4, 2 }, { "van_depot", 5, 2 },
    { "research_center", 8, 2 },
    { "wind_turbine", 3, -1 }, { "electric_pole", 1, 0 }, { "electric_pole", 7, 0 },
    { "lamp_post", 10, 0 }, { "floodlight", 12, 0 },
    { "fluid_pipe", 10, 5 }, { "fluid_pipe", 11, 5 }, { "water_tank", 12, 4 },
}

local function drawDiorama()
    local ox, oy = 494, 497 -- scene origin tile on the map (keeps grass under the whole screen)
    local zoom = math.max(2, math.floor(UI.s * 1.9 + 0.5))
    local sceneCX, sceneCY = (ox + 7) * TILE, (oy + 2.5) * TILE
    local shift = (W * 0.70 - W * 0.5) / zoom
    local cx, cy = sceneCX - shift, sceneCY
    gfx.camera(cx, cy, zoom)
    drawTerrain(cx, cy, zoom)

    -- Draw the same footprint-accurate building sprites used in the live factory,
    -- against an isolated lookup so this menu scene cannot connect to a saved map.
    local oldLookup, oldSelection, oldTool = buildingAt, selectedBuilding, currentTool
    buildingAt = {}
    selectedBuilding, currentTool = nil, "build"
    local displayBuildings = {}
    for index, entry in ipairs(DIORAMA) do
        local gx, gy = ox + entry[2], oy + entry[3]
        local width, height = footprintSize(entry[1], 0)
        local fake = {
            id = -index, type = entry[1], gx = gx, gy = gy, dir = 0, level = 1,
            powerRatio = 1, produced = 0, buffers = {}, energyJ = 0, fluidAmount = 0,
        }
        displayBuildings[#displayBuildings + 1] = fake
        for dy = 0, height - 1 do
            for dx = 0, width - 1 do buildingAt[keyFor(gx + dx, gy + dy)] = fake end
        end
    end
    for _, fake in ipairs(displayBuildings) do drawBuildingShadow(fake) end
    for _, fake in ipairs(displayBuildings) do drawBuilding(fake) end

    -- Decorative one-way amber links show the starter power topology.
    local function centerAt(id)
        for _, fake in ipairs(displayBuildings) do
            if fake.type == id then return buildingCenter(fake) end
        end
        return nil
    end
    local turbineX, turbineY = centerAt("wind_turbine")
    local poleA, poleB
    for _, fake in ipairs(displayBuildings) do
        if fake.type == "electric_pole" then
            if not poleA then poleA = fake else poleB = fake end
        end
    end
    local function linkTo(fromX, fromY, target)
        if not (fromX and target) then return end
        local tx, ty = buildingCenter(target)
        gfx.line(fromX + 1, fromY + 3, tx + 1, ty + 3, 3, 0x0a14106a)
        gfx.line(fromX, fromY, tx, ty, 2, 0xd9aa6cff)
        local dx, dy = tx - fromX, ty - fromY
        local length = math.max(1, math.sqrt(dx * dx + dy * dy))
        local ux, uy = dx / length, dy / length
        gfx.line(tx, ty, tx - ux * 7 - uy * 3, ty - uy * 7 + ux * 3, 1.5, 0xd9aa6cff)
        gfx.line(tx, ty, tx - ux * 7 + uy * 3, ty - uy * 7 - ux * 3, 1.5, 0xd9aa6cff)
    end
    if turbineX then
        linkTo(turbineX, turbineY, poleA)
        linkTo(turbineX, turbineY, poleB)
    end
    if poleA then
        local px, py = buildingCenter(poleA)
        linkTo(px, py, displayBuildings[1])
    end
    if poleB then
        local px, py = buildingCenter(poleB)
        linkTo(px, py, displayBuildings[5])
    end

    buildingAt, selectedBuilding, currentTool = oldLookup, oldSelection, oldTool
    local halfW, halfH = W / zoom * 0.5, H / zoom * 0.5
    drawCloudShadows(cx - halfW, cy - halfH, cx + halfW, cy + halfH)
    gfx.camera_reset()
end

function game.drawMenu()
    gfx.clear(0x0d1918ff)
    drawDiorama()
    gfx.camera(UI.w * 0.5, UI.h * 0.5, UI.s)
    local panelW = math.min(UI.w * 0.52, 430)
    for i = 0, 89 do
        local x = i * panelW / 90
        gfx.rect(x, 0, panelW / 90 + 1, UI.h, withAlpha(0x0b1815ff, 0.93 * (1 - i / 90) ^ 1.4))
    end
    local x = 44
    drawText("FACTORY", x, UI.h * 0.14, 34, 0xd7ebd4ff)
    drawText("FRONTIER", x, UI.h * 0.14 + 38, 34, 0xf2c97aff)
    drawText("Build a better flow.", x + 3, UI.h * 0.14 + 86, 13, 0xb2cdb9ff)
    drawText("A little grass, a lot of machinery.", x + 3, UI.h * 0.14 + 106, 11, 0x84a090ff)
    local bw, bh = math.min(260, panelW - 60), 40
    local y = UI.h * 0.14 + 146
    button(x, y, bw, bh, "NEW FACTORY", function() newFactory() end, 0x4a8660ff, false, 13)
    button(x, y + 50, bw, bh, "CONTINUE", function()
        if not tryAutosave() then say("No autosave found yet.", "error") end
    end, 0x38604fff, not storage.get("factory_autosave"), 13)
    button(x, y + 100, bw, bh, "LOAD NAMED SAVE", function()
        refreshSlots()
        selectedSave = 1
        savePage = 1
        savePurpose = "load"
        returnScreen = "menu"
        nameKeyboard = false
        screen = "saves"
    end, 0x38604fff, false, 13)
    drawText("1000 x 1000 tiles  -  touch and mouse  -  NicelyTinned", x + 2, UI.h - 28, 10, 0x6f9180ff)
    gfx.camera_reset()
end

-- ============================================================================
-- POWER, SHOP, RESEARCH
-- ============================================================================
local function backButton(label)
    button(24, UI.h - 52, 140, 32, label or "BACK TO FACTORY", function() screen = "game" end, 0x3f6a52ff, false, 11)
end

local function pagerButtons(page, pageCount, setPage)
    local x = UI.w - 24 - 190
    local y = UI.h - 52
    button(x, y, 56, 32, "PREV", function() setPage(math.max(1, page - 1)) end, PAL.btn, page <= 1, 10)
    drawCentered(page .. " / " .. pageCount, x + 95, y + 10, 11, PAL.muted)
    button(x + 134, y, 56, 32, "NEXT", function() setPage(math.min(pageCount, page + 1)) end, PAL.btn, page >= pageCount, 10)
end

function game.drawPowerDashboard()
    drawBackdrop()
    panel(16, 14, UI.w - 32, UI.h - 28, PAL.panel, PAL.border, true)
    drawText("ELECTRICAL GRID", 36, 28, 18, 0xe4edddff)
    drawFit("Watts are power flow, joules are stored energy. Route power with one-way, range-limited WIRE links.", 38, 52, UI.w - 76, 10, PAL.muted, 9)

    local cardY, cardH, gap = 76, 58, 10
    local cardW = (UI.w - 72 - gap * 3) / 4
    local cards = {
        { "GENERATION", formatPower(powerSummary.generationW), 0xf4d17dff },
        { "CONSUMPTION", formatPower(powerSummary.demandW), 0xc4d8e5ff },
        { "DELIVERED", formatPower(powerSummary.servedW), PAL.cyan },
        { "BATTERY STORAGE", formatEnergy(powerSummary.storedJ), PAL.purple },
    }
    for i, card in ipairs(cards) do
        local x = 36 + (i - 1) * (cardW + gap)
        panel(x, cardY, cardW, cardH, PAL.panel2, 0x3a5c4cff, true)
        drawFit(card[1], x + 12, cardY + 10, cardW - 24, 9, PAL.muted, 8)
        drawFit(card[2], x + 12, cardY + 28, cardW - 24, 17, card[3], 11)
    end

    local listTop = cardY + cardH + 14
    drawText("NETWORKS  " .. tostring(#powerNetworks), 38, listTop, 11, PAL.text)
    drawFit("Wires are one-way and range-limited; colors are visual labels. Poles extend range.", 140, listTop + 1, UI.w - 190, 10, PAL.dim, 9)
    local rowY, rowH = listTop + 22, 54
    local footerTop = UI.h - 52 - 34
    local maxRows = math.max(1, math.floor((footerTop - rowY) / rowH))
    if #powerNetworks == 0 then
        drawFit("No power network yet. Place a wind turbine, then wire it into electric poles and machines.", 40, rowY + 8, UI.w - 80, 11, PAL.muted, 9)
    else
        for i, network in ipairs(powerNetworks) do
            if i > maxRows then break end
            local y = rowY + (i - 1) * rowH
            panel(36, y, UI.w - 72, rowH - 6, 0x22392fff, 0x3a5c4cff, true)
            local ratio = if network.demandW > 0 then network.servedW / network.demandW else 1
            local status = if network.outageCount > 0 then "BROWNOUT" elseif network.demandW == 0 then "IDLE" else "ONLINE"
            local statusColor = if network.outageCount > 0 then PAL.bad elseif network.demandW == 0 then PAL.muted else PAL.cyan
            drawText("NETWORK " .. i, 48, y + 8, 11, PAL.text)
            drawText(status, 48 + textW("NETWORK " .. i, 11) + 12, y + 8, 11, statusColor)
            local barW = 120
            local bx = UI.w - 36 - 12 - barW
            gfx.rrect(bx, y + 11, barW, 8, 4, 0x0b1713ff)
            if ratio > 0 then
                gfx.rrect(bx, y + 11, math.max(5, barW * clamp(ratio, 0, 1)), 8, 4,
                    ratio >= 0.99 and 0x6fd49aff or (ratio > 0.6 and 0xf2c76aff or 0xff8a68ff))
            end
            drawRight(math.floor(ratio * 100) .. "%", bx - 8, y + 8, 11, PAL.text)
            local cableCap = if network.capacityW == math.huge then "local" else formatPower(network.capacityW)
            drawFit(formatPower(network.generationW) .. " gen   " .. formatPower(network.demandW) .. " load   "
                .. network.buildings .. " buildings   " .. network.cables .. " cables   " .. cableCap .. " capacity",
                48, y + 26, UI.w - 72 - 24, 10, 0xd9e6d6ff, 8)
            drawFit(string.format("%.1f%% efficient   ", network.efficiency * 100) .. formatEnergy(network.storageJ)
                .. " stored   " .. formatPower(network.lossW) .. " lost in cables", 48, y + 38, UI.w - 72 - 24, 9, PAL.muted, 8)
        end
        if #powerNetworks > maxRows then
            drawText("+ " .. (#powerNetworks - maxRows) .. " more networks", 40, rowY + maxRows * rowH, 10, PAL.muted)
        end
    end
    local solar = math.floor(solarFactor() * 100)
    drawFit("Daylight " .. solar .. "%   |   Cable losses " .. formatPower(powerSummary.lossW)
        .. "   |   Higher priority machines are powered first", 38, footerTop + 2, UI.w - 76, 10, 0xd4c18fff, 9)
    backButton()
end

function game.techRequirementText(definition)
    return "Requires " .. techName(definition.tech)
end

local function getShopBuildings()
    local result = {}
    for _, definition in ipairs(BUILDINGS) do
        if not definition.hidden then result[#result + 1] = definition end
    end
    return result
end

function game.drawShop()
    drawBackdrop()
    panel(16, 14, UI.w - 32, UI.h - 28, PAL.panel, PAL.border, true)
    drawText("BUILDING SHOP", 36, 28, 18, 0xe4edddff)
    drawFit("Build a small coal-powered business, then research ironworking and water systems.", 38, 52, UI.w - 260, 10, PAL.muted, 9)
    drawRight("$ " .. commas(money), UI.w - 38, 30, 16, PAL.gold)

    local cols = if UI.w >= 1000 then 3 else 2
    local gap = 12
    local cardH = 66
    local top = 78
    local avail = UI.h - 52 - 14 - top
    local rows = math.max(1, math.floor((avail + gap) / (cardH + gap)))
    local perPage = rows * cols
    local shopList = getShopBuildings()
    local pageCount = math.max(1, math.ceil(#shopList / perPage))
    shopPage = clamp(shopPage, 1, pageCount)
    local cardW = (UI.w - 72 - gap * (cols - 1)) / cols
    local first = (shopPage - 1) * perPage + 1
    for i = first, math.min(#shopList, first + perPage - 1) do
        local definition = shopList[i]
        local buildingID, buildingName, buildingCost = definition.id, definition.name, definition.cost
        local slot = i - first
        local x = 36 + (slot % cols) * (cardW + gap)
        local y = top + math.floor(slot / cols) * (cardH + gap)
        local locked = not isUnlocked(definition)
        panel(x, y, cardW, cardH, locked and 0x1d2f29ff or PAL.panel2, 0x3a5c4cff, true)
        drawBuildingIcon(definition, x + 8, y + 10, 44)
        local textX = x + 62
        local btnW = 64
        local textW_ = cardW - 62 - btnW - 22
        drawFit(buildingName, textX, y + 8, cardW - 62 - 54, 12, locked and PAL.dim or PAL.text, 9)
        drawRight("TIER " .. tostring(definition.tier or 1), x + cardW - 14, y + 10, 8,
            (definition.tier or 1) >= 2 and 0x83d9d0ff or 0xc4c8a6ff)
        local power = definition.power or {}
        local powerLabel = if power.wireReach then tostring(power.wireReach) .. " tile wire reach / " .. (power.wireColors or 1) .. " colors"
            elseif power.generateW then formatPower(power.generateW) .. (power.wind and " variable output" or " output")
            elseif power.demandW then power.demandW .. " W load"
            elseif power.storageJ then formatEnergy(power.storageJ) .. " storage"
            else "no power use"
        drawFit(sizeLabel(definition) .. "   " .. portCount(definition, "input") .. " in / "
            .. portCount(definition, "output") .. " out   " .. powerLabel, textX, y + 26, cardW - 62 - 12, 10, PAL.muted, 9)
        if locked then
            drawFit(game.techRequirementText(definition), textX, y + 42, textW_, 10, PAL.purple, 9)
        else
            drawFit("In stock: " .. countInventory(buildingID), textX, y + 42, textW_, 10, PAL.cyan, 9)
        end
        button(x + cardW - btnW - 8, y + cardH - 28, btnW, 22, locked and "LOCKED" or ("BUY $" .. buildingCost), function()
            if money < buildingCost then say("Not enough Money.", "error") return end
            money -= buildingCost
            inventory[buildingID] = countInventory(buildingID) + 1
            sfx("buy", { volume = 0.5 })
            say(buildingName .. " added to inventory", "quiet")
        end, 0x4d7f58ff, locked or money < buildingCost, 10)
    end
    backButton()
    pagerButtons(shopPage, pageCount, function(p) shopPage = p end)
end

function game.drawResearch()
    drawBackdrop()
    panel(16, 14, UI.w - 32, UI.h - 28, PAL.panel, PAL.border, true)
    drawText("RESEARCH TREE", 36, 28, 18, 0xe4edddff)
    drawFit("Spend research points to unlock machines, larger footprints and advanced port layouts.", 38, 52, UI.w - 260, 10, PAL.muted, 9)
    drawRight(commas(rp) .. " RP", UI.w - 38, 30, 16, PAL.purple)

    local cols, gap = 2, 12
    local cardH, top = 92, 78
    local avail = UI.h - 52 - 14 - top
    local rows = math.max(1, math.floor((avail + gap) / (cardH + gap)))
    local perPage = rows * cols
    local pageCount = math.max(1, math.ceil(#TECH / perPage))
    researchPage = clamp(researchPage, 1, pageCount)
    local cardW = (UI.w - 72 - gap) / 2
    local first = (researchPage - 1) * perPage + 1
    for i = first, math.min(#TECH, first + perPage - 1) do
        local tech = TECH[i]
        local techID, techLabel, techCost = tech.id, tech.name, tech.cost
        local slot = i - first
        local x = 36 + (slot % cols) * (cardW + gap)
        local y = top + math.floor(slot / cols) * (cardH + gap)
        local done = unlocked[techID] == true
        local prereq = game.techRequirementsMet(tech)
        panel(x, y, cardW, cardH, done and 0x294d3bff or PAL.panel2, done and 0x5f9a73ff or 0x3a5c4cff, true)
        drawFit(techLabel, x + 12, y + 8, cardW - 24 - 54, 13, PAL.text, 10)
        drawRight("Tier " .. tech.tier, x + cardW - 12, y + 10, 10, 0xe0c98dff)
        local lines = wrapText(tech.desc, cardW - 24, 10, 2)
        for li, line in ipairs(lines) do drawText(line, x + 12, y + 28 + (li - 1) * 13, 10, 0xc3d3c4ff) end
        drawFit(game.techUnlockLabel(tech), x + 12, y + 58, cardW - 24 - 128, 10, 0xa6d4b6ff, 9)
        if #game.techRequirements(tech) > 0 and not done then
            drawFit(game.techRequirementLabel(tech), x + 12, y + 73, cardW - 24 - 128, 10, prereq and PAL.dim or PAL.purple, 9)
        end
        button(x + cardW - 12 - 116, y + cardH - 32, 116, 24, done and "UNLOCKED" or ("RESEARCH  " .. techCost .. " RP"), function()
            if rp < techCost then say("Not enough Research Points.", "error") return end
            if not prereq then say("Research the prerequisite first.", "error") return end
            rp -= techCost
            unlocked[techID] = true
            sfx("research", { volume = 0.55 })
            say(techLabel .. " researched!", "quiet")
        end, done and 0x4d7955ff or 0x6a60a0ff, done or not prereq or rp < techCost, 10)
    end
    backButton()
    pagerButtons(researchPage, pageCount, function(p) researchPage = p end)
end

-- ============================================================================
-- SAVES (with a full on-screen keyboard)
-- ============================================================================
local function nameWantsCap()
    local auto = #saveName == 0 or string.sub(saveName, -1) == " "
    if shiftFlip then return not auto end
    return auto
end

local function appendName(char)
    if #saveName >= 22 then return end
    if string.match(char, "^%a$") then
        char = nameWantsCap() and string.upper(char) or string.lower(char)
    end
    saveName = saveName .. char
    shiftFlip = false
end

local function backspaceName()
    if #saveName > 0 then
        saveName = string.sub(saveName, 1, #saveName - 1)
        shiftFlip = false
    end
end

local KEY_ROWS = {
    { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" },
    { "q", "w", "e", "r", "t", "y", "u", "i", "o", "p" },
    { "a", "s", "d", "f", "g", "h", "j", "k", "l", "-" },
    { "SHIFT", "z", "x", "c", "v", "b", "n", "m", "BACKSPACE" },
    { "_", "SPACE", "DONE" },
}
local KEY_WEIGHTS = {
    SHIFT = 1.6, BACKSPACE = 2.2, SPACE = 5, DONE = 2, ["_"] = 1,
}

local function drawKeyboard(x, y, w, h)
    local gap = 4
    local keyH = clamp(math.floor((h - gap * (#KEY_ROWS - 1)) / #KEY_ROWS), 20, 34)
    for r, row in ipairs(KEY_ROWS) do
        local totalWeight = 0
        for _, key in ipairs(row) do totalWeight += KEY_WEIGHTS[key] or 1 end
        local unit = (w - gap * (#row - 1)) / totalWeight
        local kx = x
        local ky = y + (r - 1) * (keyH + gap)
        for _, key in ipairs(row) do
            local kw = unit * (KEY_WEIGHTS[key] or 1)
            local label, style = key, 0x3d5c4fff
            if string.match(key, "^%a$") then
                label = nameWantsCap() and string.upper(key) or key
            elseif key == "BACKSPACE" then
                label, style = "BACKSPACE", 0x7a4d44ff
            elseif key == "SHIFT" then
                style = shiftFlip and 0x6a9460ff or 0x4b6256ff
            elseif key == "DONE" then
                style = 0x4a8660ff
            elseif key == "SPACE" then
                label = "SPACE"
            end
            local keyId = key
            button(kx, ky, kw, keyH, label, function()
                sfx("ui_click", { volume = 0.3, bus = "ui" })
                if keyId == "BACKSPACE" then
                    backspaceName()
                    delHold = { t = 0, rate = 0 }
                elseif keyId == "SHIFT" then shiftFlip = not shiftFlip
                elseif keyId == "SPACE" then appendName(" ")
                elseif keyId == "DONE" then nameKeyboard = false
                else appendName(keyId) end
            end, style, false, 11)
            kx += kw + gap
        end
    end
end

function game.drawSaveScreen()
    drawBackdrop()
    panel(16, 14, UI.w - 32, UI.h - 28, PAL.panel, PAL.border, true)
    drawText(savePurpose == "save" and "SAVE MANAGER" or "LOAD A FACTORY", 36, 26, 18, 0xe4edddff)
    drawText("Named saves are stored on this device.", 38, 50, 10, PAL.muted)

    local leftX, leftY = 36, 72
    local leftW = clamp(UI.w * 0.34, 240, 330)
    local leftH = UI.h - leftY - 64
    panel(leftX, leftY, leftW, leftH, PAL.panel2, 0x3a5c4cff, true)
    drawText("SAVED FACTORIES", leftX + 12, leftY + 10, 10, PAL.text)
    local rowH = 32
    local perPage = math.max(1, math.floor((leftH - 38 - 40) / rowH))
    if #slots == 0 then
        drawText("No named saves yet.", leftX + 14, leftY + 40, 11, PAL.muted)
        drawFit("Start a factory, then save it here.", leftX + 14, leftY + 58, leftW - 28, 10, PAL.dim, 9)
    else
        local totalPages = math.max(1, math.ceil(#slots / perPage))
        savePage = clamp(savePage, 1, totalPages)
        local firstSlot = (savePage - 1) * perPage + 1
        for i = firstSlot, math.min(#slots, firstSlot + perPage - 1) do
            local slot = slots[i]
            local saveIndex, saveTitle = i, slot.name
            local y = leftY + 30 + (i - firstSlot) * rowH
            button(leftX + 8, y, leftW - 16, rowH - 4, (i == selectedSave and "> " or "") .. saveTitle, function()
                selectedSave = saveIndex
                saveName = saveTitle
            end, i == selectedSave and 0x5f875bff or 0x345044ff, false, 11)
        end
        local pageY = leftY + leftH - 34
        button(leftX + 8, pageY, 54, 26, "PREV", function()
            savePage = math.max(1, savePage - 1)
            selectedSave = (savePage - 1) * perPage + 1
        end, PAL.btn, savePage <= 1, 10)
        drawCentered("Page " .. savePage .. "/" .. totalPages, leftX + leftW * 0.5, pageY + 7, 10, PAL.muted)
        button(leftX + leftW - 62, pageY, 54, 26, "NEXT", function()
            savePage = math.min(totalPages, savePage + 1)
            selectedSave = (savePage - 1) * perPage + 1
        end, PAL.btn, savePage >= totalPages, 10)
    end

    local rx = leftX + leftW + 14
    local rw = UI.w - 36 - rx
    local y = leftY
    if savePurpose == "save" then
        panel(rx, y, rw, 44, PAL.panel2, 0x3a5c4cff, true)
        drawText("SAVE NAME", rx + 12, y + 7, 9, PAL.muted)
        local nameBoxX, nameBoxW = rx + 12, rw - 24 - 96
        gfx.rrect(nameBoxX, y + 19, nameBoxW, 20, 5, nameKeyboard and 0x6a9460ff or 0x3a5c4cff)
        gfx.rrect(nameBoxX + 1, y + 20, nameBoxW - 2, 18, 4, 0x0f1f1aff)
        local shown = fitText(saveName, nameBoxW - 20, 12, 10)
        drawText(shown, nameBoxX + 8, y + 21, 12, 0xf0d99eff)
        if nameKeyboard and (clock % 1) < 0.6 then
            gfx.rect(nameBoxX + 9 + textW(shown, 12), y + 22, 1.5, 14, 0xf0d99eff)
        end
        button(rx + rw - 12 - 88, y + 17, 88, 24, nameKeyboard and "HIDE KEYS" or "EDIT NAME", function()
            nameKeyboard = not nameKeyboard
        end, 0x3f6a52ff, false, 10)
        y += 52
    end
    local gap = 6
    local bw = (rw - gap * 3) / 4
    button(rx, y, bw, 32, "SAVE NEW", function()
        if savePurpose == "save" then
            saveFactory(saveName, false)
            refreshSlots()
            selectedSave = 1
            savePage = 1
        else
            say("Open a factory before saving.", "error")
        end
    end, 0x4b7956ff, savePurpose ~= "save", 11)
    button(rx + (bw + gap), y, bw, 32, "OVERWRITE", function()
        local slot = slots[selectedSave]
        if slot and savePurpose == "save" then
            saveFactory(slot.name, false)
            saveName = slot.name
            refreshSlots()
        else say("Select a saved factory first.", "error") end
    end, 0x5f6c48ff, savePurpose ~= "save" or slots[selectedSave] == nil, 11)
    button(rx + (bw + gap) * 2, y, bw, 32, "LOAD", function()
        local slot = slots[selectedSave]
        if slot then loadSave(slot.key) else say("Select a save first.", "error") end
    end, 0x4a7468ff, slots[selectedSave] == nil, 11)
    button(rx + (bw + gap) * 3, y, bw, 32, "DELETE", function()
        if slots[selectedSave] then deleteSave(selectedSave) else say("Select a save first.", "error") end
    end, 0x80504aff, slots[selectedSave] == nil, 11)
    y += 42
    if savePurpose == "save" and nameKeyboard then
        local kbH = UI.h - 64 - y
        drawKeyboard(rx, y, rw, kbH)
    elseif savePurpose == "save" then
        drawFit("Tap EDIT NAME to rename this save. A physical keyboard works too.", rx + 4, y + 6, rw - 8, 10, PAL.dim, 9)
    end
    button(36, UI.h - 52, 122, 32, "BACK", function()
        nameKeyboard = false
        screen = returnScreen
    end, 0x3f6a52ff, false, 11)
end

-- ============================================================================
-- INPUT
-- ============================================================================
local function handleWorldTap(sx, sy)
    local gx, gy = tileAtScreen(sx, sy)
    if not tileInside(gx, gy) then return end
    local b = atTile(gx, gy)
    if currentTool == "build" then
        if moveBuildingId then return end
        if countInventory(selectedBuild) <= 0 then
            say("No " .. def(selectedBuild).name .. " in inventory. Buy more in SHOP.", "error")
            return
        end
        if quickPlace then
            local ox, oy = pendingOrigin(gx, gy)
            placeBuilding(selectedBuild, ox, oy)
            return
        end
        if pendingPlace then
            local ox, oy, w, h = pendingOrigin(pendingPlace.tx, pendingPlace.ty)
            if gx >= ox and gx < ox + w and gy >= oy and gy < oy + h then
                confirmPlacement()
                return
            end
        end
        pendingPlace = { tx = gx, ty = gy }
        sfx("ui_click", { volume = 0.3, bus = "ui" })
    elseif currentTool == "delete" then
        if not b then say("Nothing to remove here.", "error") return end
        for i, candidate in ipairs(buildings) do
            if candidate.id == b.id then table.remove(buildings, i) break end
        end
        inventory[b.type] = countInventory(b.type) + 1
        removeWiresFor(b.id)
        rebuildLookup()
        if selectedBuilding == b.id then selectedBuilding = nil end
        if moveBuildingId == b.id then moveBuildingId = nil end
        sfx("delete", { volume = 0.5 })
        say(def(b.type).name .. " returned to inventory", "quiet")
    elseif currentTool == "wire" then
        if not b then say("Tap a generator or electric pole to start a wire.", "error") return end
        if not wireStart then
            local sourcePower = def(b.type).power or {}
            if not (sourcePower.generateW or sourcePower.storageJ or sourcePower.wireReach) then
                say("A wire must start at a generator, battery or electric pole.", "error")
                return
            end
            wireStart = b.id
            local reach = sourcePower.wireReach or 6
            say("Wire source selected. Reach: " .. reach .. " tiles. Tap its destination.")
        else
            if wireStart == b.id then wireStart = nil return end
            local first
            for _, candidate in ipairs(buildings) do if candidate.id == wireStart then first = candidate break end end
            if first then
                local ax, ay = buildingCenter(first)
                local bx, by = buildingCenter(b)
                local distance = math.sqrt((ax - bx)^2 + (ay - by)^2) / TILE
                local sourcePower = def(first.type).power or {}
                local reach = sourcePower.wireReach or 6
                if distance > reach then
                    say("Wire out of reach (" .. reach .. " tiles). Add an electric pole to extend it.", "error")
                else
                    local existingIndex = nil
                    for wi, wire in ipairs(wires) do
                        if (wire.from or wire.a) == first.id and (wire.to or wire.b) == b.id
                            and (wire.color or 1) == wireColorIndex then existingIndex = wi break end
                    end
                    if existingIndex then
                        table.remove(wires, existingIndex)
                        sfx("wire_cut", { volume = 0.5 })
                        say("One-way wire disconnected.", "quiet")
                    else
                        local cableEfficiency = clamp(0.997 - distance * 0.00045, 0.90, 0.997)
                        wires[#wires + 1] = {
                            from = first.id, to = b.id, color = wireColorIndex,
                            maxW = 1800, efficiency = cableEfficiency, lastW = 0,
                        }
                        sfx("wire", { volume = 0.5 })
                        say("One-way " .. (wireColorIndex == 1 and "amber" or "blue") .. " wire connected.", "quiet")
                    end
                end
            end
            wireStart = nil
        end
    elseif currentTool == "inspect" then
        selectedBuilding = b and b.id or nil
        if b then say(def(b.type).name .. " inspected") end
    elseif currentTool == "edit" then
        if moveBuildingId then
            local moving
            for _, candidate in ipairs(buildings) do if candidate.id == moveBuildingId then moving = candidate break end end
            if moving then
                local valid, reason = canPlaceBuilding(moving.type, gx, gy, moving.dir, moving.id)
                if valid then
                    local dx, dy = gx - moving.gx, gy - moving.gy
                    local oldWidth, oldHeight = footprintSize(moving.type, moving.dir)
                    for _, item in ipairs(items) do
                        if item.gx >= moving.gx and item.gy >= moving.gy
                            and item.gx < moving.gx + oldWidth and item.gy < moving.gy + oldHeight then
                            item.gx += dx
                            item.gy += dy
                        end
                    end
                    moving.gx, moving.gy = gx, gy
                    local removedWires = pruneOutOfRangeWires()
                    rebuildLookup()
                    selectedBuilding = moving.id
                    moveBuildingId = nil
                    sfx("build", { volume = 0.4, pitch = 1.15 })
                    say(removedWires > 0 and ("Building moved; " .. removedWires .. " out-of-range wire(s) removed.")
                        or "Building repositioned with its full footprint.", "quiet")
                else
                    say(reason == "outside map" and "The full footprint must fit inside the map." or "The destination footprint is occupied.", "error")
                end
            end
        elseif b then
            selectedBuilding = b.id
            moveBuildingId = b.id
            say("Tap the new top-left tile for the entire " .. sizeLabel(def(b.type), b.dir) .. " building.")
        else
            selectedBuilding = nil
        end
    end
end

function game.loadSmooth(path)
    -- cloud shadows need smooth scaling; fall back to the default filter if unsupported
    local ok, result = pcall(gfx.image, path, "linear")
    if ok and result then return result end
    return loadImage(path)
end

function game.load()
    computeUI()
    grass = {
        loadImage("spr/grass_1.png"),
        loadImage("spr/grass_2.png"),
        loadImage("spr/grass_3.png"),
        loadImage("spr/grass_4.png"),
    }
    decorImages = {}
    for _, name in ipairs({ "deco_tuft_1", "deco_tuft_2", "deco_tuft_3", "deco_flower_white", "deco_flower_yellow",
        "deco_flower_pink", "deco_tuft_1", "deco_tuft_2", "deco_stones" }) do
        local image = loadImage("spr/" .. name .. ".png")
        if image then decorImages[#decorImages + 1] = image end
    end
    cloudLayers = {
        { image = game.loadSmooth("spr/cloud_shadow_1.png"), size = 1536, vx = 11, vy = 4.2, ox = 120, oy = 340, strength = 1.0 },
        { image = game.loadSmooth("spr/cloud_shadow_2.png"), size = 2304, vx = 6.5, vy = 2.4, ox = 900, oy = 150, strength = 0.85 },
    }
    buildingTextures = {}
    for _, definition in ipairs(BUILDINGS) do
        local loaded = {}
        if definition.texture then
            loaded.default = loadImage(definition.texture)
        end
        for facing, path in pairs(definition.textureRotations or {}) do
            if path then loaded[facing] = loadImage(path) end
        end
        buildingTextures[definition.id] = loaded
    end
    -- Direction-mask pipe artwork: 0..15 covers caps, straights, elbows, tees and crosses.
    for mask = 0, 15 do
        buildingTextures["__pipe_item_" .. tostring(mask)] = loadImage("spr/pipes/item_" .. tostring(mask) .. ".png")
        buildingTextures["__pipe_fluid_" .. tostring(mask)] = loadImage("spr/pipes/fluid_" .. tostring(mask) .. ".png")
    end
    for _, name in ipairs({ "ui_click", "build", "cash", "delete", "error", "wire", "wire_cut", "research", "upgrade", "buy", "power_low" }) do
        sounds[name] = loadSound("snd/" .. name .. ".wav")
    end
    sounds.click = sounds.ui_click
    pcall(function() bgm = Audio.play_music("mus/bgm_normal.wav", { volume = 0.38, fade = 1.5, loop = true }) end)
    refreshSlots()
    saveName = "My Factory"
end

function game.resize()
    computeUI()
    clampCamera()
end

function game.pointerToUI(x, y)
    return x / UI.s, y / UI.s
end

function game.pointer(phase, id, x, y)
    if phase == "down" then
        pointers[id] = { x = x, y = y }
        local ux, uy = game.pointerToUI(x, y)
        if hitButton(ux, uy) then
            gesture = nil
            return
        end
        if screen == "game" and insideBlocker(ux, uy) then
            gesture = nil
            return
        end
        if screen == "game" then
            gesture = {
                id = id, x = x, y = y, lastX = x, lastY = y, moved = false,
                dragPipe = isPipeBuildSelected() and countInventory(selectedBuild) > 0, dragStarted = false,
            }
        end
        local count = 0
        for _ in pairs(pointers) do count += 1 end
        if count >= 2 then
            local pts = {}
            for _, p in pairs(pointers) do pts[#pts + 1] = p end
            if #pts >= 2 then
                pinchDistance = math.sqrt((pts[1].x - pts[2].x)^2 + (pts[1].y - pts[2].y)^2)
                pinchCenter = { x = (pts[1].x + pts[2].x) * 0.5, y = (pts[1].y + pts[2].y) * 0.5 }
                gesture = nil
            end
        end
    elseif phase == "move" then
        local p = pointers[id]
        if p then
            local oldX, oldY = p.x, p.y
            p.x, p.y = x, y
            if gesture and gesture.id == id then gesture.lastX, gesture.lastY = x, y end
            local count = 0
            for _ in pairs(pointers) do count += 1 end
            if count >= 2 and screen == "game" then
                local pts = {}
                for _, point in pairs(pointers) do pts[#pts + 1] = point end
                if #pts >= 2 then
                    local distance = math.sqrt((pts[1].x - pts[2].x)^2 + (pts[1].y - pts[2].y)^2)
                    local center = { x = (pts[1].x + pts[2].x) * 0.5, y = (pts[1].y + pts[2].y) * 0.5 }
                    if pinchDistance and pinchDistance > 1 then
                        local oldZoom = camera.zoom
                        local anchorX = camera.x + (center.x - W * 0.5) / oldZoom
                        local anchorY = camera.y + (center.y - H * 0.5) / oldZoom
                        camera.zoom = clamp(oldZoom * distance / pinchDistance, 0.35, 2.6)
                        camera.x = anchorX - (center.x - W * 0.5) / camera.zoom
                        camera.y = anchorY - (center.y - H * 0.5) / camera.zoom
                        clampCamera()
                    end
                    pinchDistance, pinchCenter = distance, center
                end
            elseif gesture and gesture.id == id and screen == "game" then
                local total = math.sqrt((x - gesture.x)^2 + (y - gesture.y)^2)
                if total > 6 then gesture.moved = true end
                if gesture.moved and gesture.dragPipe and isPipeBuildSelected() then
                    -- Track the endpoint while dragging. The actual run is laid on
                    -- release as one Manhattan path, so diagonal pointer motion
                    -- does not create a staircase of unnecessary elbows.
                    gesture.dragStarted = true
                elseif gesture.moved then
                    camera.x -= (x - oldX) / camera.zoom
                    camera.y -= (y - oldY) / camera.zoom
                    clampCamera()
                end
            end
        end
    else
        local p = pointers[id]
        if phase == "up" and p and gesture and gesture.id == id and screen == "game" and not gesture.moved then
            handleWorldTap(x, y)
        elseif phase == "up" and gesture and gesture.id == id and gesture.dragStarted then
            local startX, startY = tileAtScreen(gesture.x, gesture.y)
            local endX, endY = tileAtScreen(gesture.lastX, gesture.lastY)
            if not autoPlacePipeTile(startX, startY) then
                say(countInventory(selectedBuild) <= 0 and "Pipe inventory empty. Buy more in SHOP."
                    or "Pipe run must start on an empty tile or matching pipe.", "error")
            elseif autoPlacePipeLine(startX, startY, endX, endY) then
                say("Pipe run placed with a minimum-turn route.", "quiet")
            end
        end
        pointers[id] = nil
        delHold = nil
        local count = 0
        for _ in pairs(pointers) do count += 1 end
        if count < 2 then pinchDistance, pinchCenter = nil, nil end
        if gesture and gesture.id == id then gesture = nil end
    end
end

function game.isBackspace(name)
    return name == "backspace" or name == "bksp" or name == "delete"
end

function game.key(name, down)
    if game.isBackspace(name) and not down then delHold = nil end
    if not down then return end
    if screen == "saves" and savePurpose == "save" and nameKeyboard then
        if game.isBackspace(name) then
            backspaceName()
        elseif name == "space" then
            appendName(" ")
        elseif name == "enter" or name == "return" then
            nameKeyboard = false
        elseif name == "minus" or name == "-" then
            appendName("-")
        elseif name == "underscore" or name == "_" then
            appendName("_")
        elseif name == "escape" then
            nameKeyboard = false
        elseif string.match(name, "^[a-z0-9]$") then
            appendName(name)
        elseif string.match(name, "^[A-Z]$") then
            appendName(string.lower(name))
        end
        return
    end
    if name == "escape" then
        if screen == "game" and pendingPlace then pendingPlace = nil
        elseif screen == "game" then saveFactory("Autosave", true); screen = "menu"
        elseif screen == "menu" then engine.quit()
        else screen = if screen == "saves" then returnScreen else "game" end
    elseif screen == "game" then
        if name == "b" then currentTool = "build"; pendingPlace = nil
        elseif name == "d" then currentTool = "delete"; pendingPlace = nil
        elseif name == "w" then currentTool = "wire"; pendingPlace = nil
        elseif name == "e" then currentTool = "edit"; pendingPlace = nil
        elseif name == "i" then currentTool = "inspect"; pendingPlace = nil
        elseif name == "enter" or name == "return" then confirmPlacement()
        elseif name == "g" then returnScreen = "game"; screen = "power"
        elseif name == "f" then flashlightEnabled = not flashlightEnabled; say(flashlightEnabled and "Camera flashlight enabled." or "Camera flashlight disabled.")
        elseif name == "r" then
            if currentTool == "build" then
                buildRotation = (buildRotation + 1) % 4
                say("Facing " .. ({ "East", "South", "West", "North" })[buildRotation + 1]
                    .. " / " .. sizeLabel(def(selectedBuild), buildRotation))
            else
                rotateSelected(1)
            end
        elseif name == "left" then camera.x -= 80 / camera.zoom
        elseif name == "right" then camera.x += 80 / camera.zoom
        elseif name == "up" then camera.y -= 80 / camera.zoom
        elseif name == "down" then camera.y += 80 / camera.zoom
        end
        clampCamera()
    elseif name == "enter" and screen == "menu" then
        newFactory()
    end
end

function game.update(dt)
    dt = math.min(dt, 0.1)
    clock += dt
    if toast.time > 0 then toast.time = math.max(0, toast.time - dt) end
    if delHold then
        -- hold the on-screen BACKSPACE key to erase continuously
        delHold.t += dt
        if delHold.t > 0.42 then
            delHold.rate += dt
            while delHold.rate >= 0.055 do
                delHold.rate -= 0.055
                backspaceName()
            end
        end
    end
    if powerWarnCooldown > 0 then powerWarnCooldown -= dt end
    if screen == "game" or screen == "power" then
        updateFactory(dt)
        local brownout = powerSummary.demandW > 0 and powerSummary.servedW < powerSummary.demandW * 0.97
        if brownout and not wasBrownout and powerWarnCooldown <= 0 then
            sfx("power_low", { volume = 0.35 })
            powerWarnCooldown = 25
        end
        wasBrownout = brownout
        autosaveTimer += dt
        if autosaveTimer >= 30 then
            autosaveTimer = 0
            pcall(function() saveFactory("Autosave", true) end)
        end
        if screen == "game" then
            local wheelX, wheelY = input.wheel()
            if wheelY ~= 0 then
                camera.zoom = clamp(camera.zoom * (if wheelY > 0 then 1.12 else 0.89), 0.35, 2.6)
                clampCamera()
            end
        end
    end
end

function game.draw()
    computeUI()
    uiButtons = {}
    uiBlockers = {}
    if screen == "menu" then
        game.drawMenu()
    elseif screen == "game" then
        game.drawGame()
    else
        gfx.camera(UI.w * 0.5, UI.h * 0.5, UI.s)
        if screen == "shop" then
            game.drawShop()
        elseif screen == "power" then
            game.drawPowerDashboard()
        elseif screen == "research" then
            game.drawResearch()
        elseif screen == "saves" then
            game.drawSaveScreen()
        end
        gfx.camera_reset()
    end
    if toast.time > 0 and screen ~= "game" then
        gfx.camera(UI.w * 0.5, UI.h * 0.5, UI.s)
        local a = clamp(toast.time / 0.35, 0, 1)
        local text, size = fitText(toast.text, math.max(160, UI.w - 460), 11, 9)
        local tw = textW(text, size)
        local px, py = (UI.w - tw - 28) * 0.5, UI.h - 50
        panel(px, py, tw + 28, 28, withAlpha(0x14281fff, 0.96 * a), withAlpha(PAL.border, a), true)
        drawText(text, px + 14, py + (28 - lineH(size)) * 0.5, size, withAlpha(0xf5f6ecff, a))
        gfx.camera_reset()
    end
end

return game
