-- Factory Frontier
-- A touch-friendly factory sandbox built entirely inside game/.
-- The map is 1000 x 1000 grass tiles. Items move through machines and belts;
-- only Money and Research Points are currencies.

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
local shaderClouds = nil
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
local selectedBuild = "conveyor"
local buildRotation = 0
local buildInventoryPage = 1
local currentTool = "build"
local wireStart = nil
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
local uiText = {}

local TECH = {
    { id = "metalworks", name = "Metalworks", tier = 1, cost = 18, desc = "Unlocks the Smelter and turns raw ore into plates.", unlocks = "smelter" },
    { id = "fast_logistics", name = "Turbo Logistics", tier = 1, cost = 32, desc = "Unlocks faster conveyor belts.", unlocks = "fast_belt" },
    { id = "assembly", name = "Mechanical Assembly", tier = 2, cost = 58, requires = "metalworks", desc = "Unlocks the Assembler and the gear production chain.", unlocks = "assembler" },
    { id = "automation", name = "Smart Routing", tier = 2, cost = 86, requires = "fast_logistics", desc = "Unlocks splitters for branching factory lines.", unlocks = "splitter" },
    { id = "foundry_tech", name = "Heavy Foundry", tier = 2, cost = 105, requires = "metalworks", desc = "Unlocks a 2x2 multi-port foundry with two input and two output ports.", unlocks = "foundry" },
    { id = "assembly_plant_tech", name = "Industrial Assembly", tier = 3, cost = 155, requires = "assembly", desc = "Unlocks a 3x2 plant with separate inlets for each plate feed.", unlocks = "assembly_plant" },
    { id = "sorting_hub_tech", name = "Item Routing Matrix", tier = 3, cost = 125, requires = "automation", desc = "Unlocks a 2x4 item router with four filtered output lines.", unlocks = "sorting_hub" },
}

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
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
    return BUILDINGS[2]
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

local function say(message)
    toast.text = message
    toast.time = 2.4
    if sounds.click then pcall(function() sounds.click:play({ volume = 0.28, pitch = 0.92 + math.random() * 0.16, bus = "ui" }) end) end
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

local function portAt(building, gx, gy, role, side, itemKind)
    for _, sourcePort in ipairs(def(building.type).ports or {}) do
        if sourcePort.role == role and (sourcePort.channel or "item") == "item" then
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
    -- A complete day/night cycle lasts three in-game minutes.
    local phase = (clock % 180) / 180
    local sun = math.max(0, math.sin(phase * math.pi * 2))
    local cloud = 0.92 + 0.08 * math.sin(clock * 0.17)
    return 0.04 + sun * 0.96 * cloud
end

local function powerOutputFor(building, dt)
    local p = def(building.type).power or {}
    local output = p.generateW or 0
    if p.solar then output *= solarFactor() end
    if p.wind then output *= 0.72 + 0.22 * math.sin(clock * 0.09 + building.id) end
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
        split = 0,
        routeCursor = 0,
        produced = 0,
        energyJ = 0,
        powerRatio = 0,
    }
    nextBuildingId += 1
    buildings[#buildings + 1] = b
    rebuildLookup()
    return b
end

local function removeWiresFor(id)
    for i = #wires, 1, -1 do
        if wires[i].a == id or wires[i].b == id then table.remove(wires, i) end
    end
end

local function newFactory()
    buildings = {}
    buildingAt = {}
    items = {}
    wires = {}
    powerNetworks = {}
    powerSummary = { generationW = 0, demandW = 0, servedW = 0, storedJ = 0, lossW = 0, networks = 0 }
    inventory = {}
    for _, definition in ipairs(BUILDINGS) do inventory[definition.id] = 0 end
    unlocked = {}
    for _, tech in ipairs(TECH) do unlocked[tech.id] = false end
    money, rp = 650, 0
    nextBuildingId = 1
    selectedBuilding, moveBuildingId, wireStart = nil, nil, nil
    currentTool, selectedBuild, buildRotation = "build", "conveyor", 0
    buildInventoryPage = 1
    local cx, cy = 500, 500
    autosaveTimer = 0
    camera.x, camera.y, camera.zoom = (cx + 0.5) * TILE, (cy + 0.5) * TILE, 1.0
    screen = "game"
    say("Empty site ready. Buy a power source and start building.")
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
            split = b.split, routeCursor = b.routeCursor or 0, produced = b.produced,
            energyJ = b.energyJ or 0,
        }
    end
    for _, it in ipairs(items) do
        savedItems[#savedItems + 1] = {
            gx = it.gx, gy = it.gy, dir = it.dir, progress = it.progress,
            kind = it.kind, wait = it.wait or 0, pendingRoute = it.pendingRoute == true,
        }
    end
    for _, wire in ipairs(wires) do
        savedWires[#savedWires + 1] = { a = wire.a, b = wire.b, maxW = wire.maxW or 1800, efficiency = wire.efficiency or 0.985 }
    end
    return {
        version = 3, name = name, money = money, rp = rp,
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
    say("Saved: " .. name)
    return true
end

local function applyPayload(data)
    if type(data) ~= "table" or type(data.buildings) ~= "table" then
        say("That save file is not a valid factory.")
        return false
    end
    buildings = data.buildings or {}
    items = data.items or {}
    wires = data.wires or {}
    inventory = data.inventory or {}
    unlocked = data.unlocked or {}
    money = tonumber(data.money) or 0
    rp = tonumber(data.rp) or 0
    nextBuildingId = tonumber(data.nextBuildingId) or (#buildings + 1)
    for _, b in ipairs(buildings) do
        b.dir = b.dir or 0
        b.timer = b.timer or 0
        b.buffer = b.buffer or 0
        b.buffers = b.buffers or {}
        if b.type == "assembler" and (b.buffer or 0) > 0 and (b.buffers.plate or 0) == 0 then
            b.buffers.plate = b.buffer
        end
        b.split = b.split or 0
        b.routeCursor = b.routeCursor or 0
        b.produced = b.produced or 0
        b.energyJ = math.max(0, tonumber(b.energyJ) or 0)
        b.powerRatio = 0
        b.level = b.level or 1
        if b.id >= nextBuildingId then nextBuildingId = b.id + 1 end
    end
    for _, wire in ipairs(wires) do
        wire.maxW = tonumber(wire.maxW) or 1800
        wire.efficiency = clamp(tonumber(wire.efficiency) or 0.985, 0.5, 1)
    end
    for _, it in ipairs(items) do
        it.progress = it.progress or 0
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
    screen = "game"
    autosaveTimer = 0
    say("Factory loaded.")
    return true
end

local function loadSave(key)
    local raw = storage.get(key)
    if not raw then say("Save not found.") return false end
    local ok, data = pcall(Json.decode, raw)
    if not ok then say("Save data could not be read.") return false end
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

local function connectedOutputPort(building, itemKind, preferredId, desiredSide, roundRobin)
    local candidates = {}
    for _, sourcePort in ipairs(def(building.type).ports or {}) do
        if sourcePort.role == "output" and (sourcePort.channel or "item") == "item"
            and (not preferredId or sourcePort.id == preferredId) then
            local port = orientedPort(building, sourcePort)
            if (desiredSide == nil or port.side == desiredSide) and portAccepts(port, itemKind) then
                local dx, dy = directionDelta(port.side)
                local nextX, nextY = port.gx + dx, port.gy + dy
                local destination = atTile(nextX, nextY)
                if destination and portAt(destination, nextX, nextY, "input", (port.side + 2) % 4, itemKind) then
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

local function spawnAtOutput(building, itemKind, port)
    if not port then return false end
    items[#items + 1] = {
        gx = port.gx, gy = port.gy, dir = port.side,
        progress = 0, kind = itemKind, wait = 0.18, pendingRoute = false,
    }
    building.produced = (building.produced or 0) + 1
    return true
end

local function placeBuilding(id, gx, gy)
    if countInventory(id) <= 0 then say("No " .. def(id).name .. " in inventory.") return end
    if not isUnlocked(def(id)) then say("Research required.") return end
    local valid, reason = canPlaceBuilding(id, gx, gy, buildRotation)
    if not valid then
        say(reason == "outside map" and "The full footprint must fit inside the map." or "The full building footprint is occupied.")
        return
    end
    inventory[id] -= 1
    local b = addBuilding(id, gx, gy, buildRotation, 1)
    selectedBuilding = b.id
    if sounds.build then pcall(function() sounds.build:play({ volume = 0.45, bus = "sfx" }) end) end
    say(def(id).name .. " " .. sizeLabel(def(id), buildRotation) .. " placed")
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
            local port = connectedOutputPort(building, output.item, output.port)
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

    for itemKind, amount in pairs(recipe.inputs or {}) do
        building.buffers[itemKind] = (building.buffers[itemKind] or 0) - amount
    end
    for index, output in ipairs(recipe.outputs or {}) do
        local amount = output.count or 1
        for _ = 1, amount do spawnAtOutput(building, output.item, selectedPorts[index]) end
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
    local port = connectedOutputPort(building, item.kind, nil, nil, machine == "splitter")
    if not port then return false end
    setItemOnPort(item, port, 0.06)
    return true
end

local function routeItem(item, dt)
    if item.wait and item.wait > 0 then
        item.wait = math.max(0, item.wait - dt)
        return true
    end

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
        local inputPort = portAt(destination, nx, ny, "input", (item.dir + 2) % 4, item.kind)
        if not inputPort then item.progress = 0.96 return true end

        local machine = def(destination.type).machine
        local destinationDemand = (def(destination.type).power or {}).demandW or 0
        if destinationDemand > 0 and (destination.powerRatio or 0) <= 0 then
            item.progress = 0.96
            return true
        end
        item.progress -= 1

        if machine == "belt" then
            local outputPort = portAt(destination, nx, ny, "output", nil, item.kind)
            if not outputPort then item.progress = 0.96 return true end
            item.gx, item.gy = nx, ny
            item.dir = outputPort.side
        elseif machine == "pipe" then
            local outputPort = portAt(destination, nx, ny, "output", item.dir, item.kind)
            if not outputPort then item.progress = 0.96 return true end
            item.gx, item.gy = nx, ny
        elseif machine == "splitter" or machine == "router" then
            item.gx, item.gy = nx, ny
            item.pendingRoute = true
            if not resolvePendingRoute(item, destination) then
                item.progress = 0
                return true
            end
        elseif machine == "recipe" then
            destination.buffers = destination.buffers or {}
            destination.buffers[item.kind] = (destination.buffers[item.kind] or 0) + 1
            removeItem(item)
            tryRunRecipe(destination)
            return false
        elseif machine == "seller" then
            money += sellValue(item.kind) * (destination.level or 1)
            destination.produced = (destination.produced or 0) + 1
            if sounds.cash and destination.produced % 5 == 0 then
                pcall(function() sounds.cash:play({ volume = 0.24, pitch = 1.0 + math.random() * 0.12, bus = "sfx" }) end)
            end
            removeItem(item)
            return false
        elseif machine == "lab" then
            local points = if item.kind == "ore" then 1 elseif item.kind == "plate" then 3 elseif item.kind == "gear" then 8 else 1
            rp += points * (destination.level or 1)
            destination.produced = (destination.produced or 0) + 1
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

    local byId, links, edgeLinks = {}, {}, {}
    for _, b in ipairs(buildings) do
        byId[b.id] = b
        links[b.id] = {}
        edgeLinks[b.id] = {}
        b.powerRatio = 1
        local p = def(b.type).power or {}
        if p.storageJ then
            b.energyJ = clamp(tonumber(b.energyJ) or 0, 0, p.storageJ)
        end
    end

    for _, wire in ipairs(wires) do
        if byId[wire.a] and byId[wire.b] then
            links[wire.a][#links[wire.a] + 1] = wire.b
            links[wire.b][#links[wire.b] + 1] = wire.a
            edgeLinks[wire.a][#edgeLinks[wire.a] + 1] = wire
            edgeLinks[wire.b][#edgeLinks[wire.b] + 1] = wire
        end
    end

    local visited, assignedWires = {}, {}
    for _, root in ipairs(buildings) do
        if not visited[root.id] then
            local group, groupWires = {}, {}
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

            local generatorW, demandW, storageJ = 0, 0, 0
            local batteryDischargeW, batteryChargeW = 0, 0
            local cableCapacityW, efficiencyTotal, cableCount = 0, 0, 0
            local consumers, batteries = {}, {}
            local groupGeneratorW = {}

            for _, member in ipairs(group) do
                for _, wire in ipairs(edgeLinks[member.id]) do
                    if not assignedWires[wire] then
                        assignedWires[wire] = true
                        groupWires[#groupWires + 1] = wire
                        wire.lastW = 0
                        wire.maxW = tonumber(wire.maxW) or 1800
                        wire.efficiency = clamp(tonumber(wire.efficiency) or 0.985, 0.5, 1)
                        cableCapacityW += wire.maxW
                        efficiencyTotal += wire.efficiency
                        cableCount += 1
                    end
                end
            end

            for _, b in ipairs(group) do
                local p = def(b.type).power or {}
                local output = powerOutputFor(b, dt)
                if output > 0 then
                    generatorW += output
                    groupGeneratorW[#groupGeneratorW + 1] = { building = b, outputW = output }
                end
                local demand = p.demandW or 0
                if demand > 0 then
                    demandW += demand
                    consumers[#consumers + 1] = {
                        building = b,
                        demandW = demand,
                        priority = p.priority or 1,
                    }
                end
                if p.storageJ then
                    storageJ += b.energyJ or 0
                    local batteryEfficiency = math.sqrt(clamp(p.roundTripEfficiency or 1, 0.01, 1))
                    batteryDischargeW += math.min(p.maxDischargeW or 0, (b.energyJ or 0) * batteryEfficiency / dt)
                    batteryChargeW += p.maxChargeW or 0
                    batteries[#batteries + 1] = b
                end
            end

            table.sort(consumers, function(a, b)
                if a.priority == b.priority then return a.building.id < b.building.id end
                return a.priority > b.priority
            end)

            local efficiency = if cableCount > 0 then efficiencyTotal / cableCount else 1
            local transmissionCapacity = if cableCount > 0 then cableCapacityW else math.huge
            local possibleDeliveryW = math.min(transmissionCapacity * efficiency, (generatorW + batteryDischargeW) * efficiency)
            local remainingW = possibleDeliveryW
            local servedW = 0
            local outages = 0

            for _, consumer in ipairs(consumers) do
                local suppliedW = math.min(consumer.demandW, remainingW)
                consumer.building.powerRatio = clamp(suppliedW / consumer.demandW, 0, 1)
                consumer.building.powerReceivedW = suppliedW
                remainingW = math.max(0, remainingW - suppliedW)
                servedW += suppliedW
                if suppliedW + 0.001 < consumer.demandW then outages += 1 end
            end

            local sourceRequiredW = if servedW > 0 then servedW / efficiency else 0
            local generatorUsedW = math.min(generatorW, sourceRequiredW)
            local batteryUsedW = math.max(0, sourceRequiredW - generatorW)

            -- Drain batteries only for the portion of demand not met by live generation.
            local batteryNeedJ = batteryUsedW * dt
            for _, b in ipairs(batteries) do
                if batteryNeedJ <= 0 then break end
                local p = def(b.type).power or {}
                local batteryEfficiency = math.sqrt(clamp(p.roundTripEfficiency or 1, 0.01, 1))
                local maxOutputJ = math.min((p.maxDischargeW or 0) * dt, (b.energyJ or 0) * batteryEfficiency)
                local outputJ = math.min(maxOutputJ, batteryNeedJ)
                local storedDrawJ = outputJ / batteryEfficiency
                b.energyJ = math.max(0, (b.energyJ or 0) - storedDrawJ)
                batteryNeedJ -= outputJ
            end

            -- Charge storage from generation that was not needed by consumers.
            local surplusW = math.max(0, generatorW - generatorUsedW)
            local cableRoomW = if cableCount > 0 then math.max(0, transmissionCapacity - sourceRequiredW) else math.huge
            local chargeBudgetW = math.min(surplusW, batteryChargeW, cableRoomW)
            local initialChargeBudgetW = chargeBudgetW
            local chargedJ = 0
            for _, b in ipairs(batteries) do
                if chargeBudgetW <= 0 then break end
                local p = def(b.type).power or {}
                local capacityJ = p.storageJ or 0
                local freeJ = math.max(0, capacityJ - (b.energyJ or 0))
                local batteryEfficiency = math.sqrt(clamp(p.roundTripEfficiency or 1, 0.01, 1))
                local chargeW = math.min(p.maxChargeW or 0, chargeBudgetW, freeJ / (dt * efficiency * batteryEfficiency))
                local addedJ = chargeW * dt * efficiency * batteryEfficiency
                b.energyJ = math.min(capacityJ, (b.energyJ or 0) + addedJ)
                chargedJ += addedJ
                chargeBudgetW -= chargeW
            end

            local chargeFlowW = initialChargeBudgetW - chargeBudgetW
            local totalLineFlowW = sourceRequiredW + chargeFlowW
            local lossW = totalLineFlowW * (1 - efficiency)
            local wireLoadW = if cableCount > 0 then totalLineFlowW / cableCount else 0
            for _, wire in ipairs(groupWires) do
                wire.lastW = wireLoadW
            end

            local network = {
                buildings = #group,
                generators = #groupGeneratorW,
                consumers = #consumers,
                cables = cableCount,
                generationW = generatorW,
                demandW = demandW,
                servedW = servedW,
                storageJ = 0,
                lossW = lossW,
                capacityW = transmissionCapacity,
                efficiency = efficiency,
                outageCount = outages,
                solarFactor = solarFactor(),
            }
            for _, b in ipairs(group) do
                local p = def(b.type).power or {}
                if p.storageJ then network.storageJ += b.energyJ or 0 end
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
        if definition.machine == "producer" then
            building.timer = (building.timer or 0) + poweredDt
            local interval = (definition.interval or 2.7) / (1 + ((building.level or 1) - 1) * 0.2)
            if building.timer >= interval and powerRatio > 0 then
                local port = connectedOutputPort(building, definition.product)
                if port then
                    building.timer -= interval
                    spawnAtOutput(building, definition.product, port)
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
        local alive = routeItem(item, dt)
        if not alive and items[i] == item then table.remove(items, i) end
    end
end

local function drawText(text, x, y, size, color)
    gfx.text(tostring(text), x, y, size or 12, color or 0xffffffff)
end

local function panel(x, y, w, h, color)
    gfx.rrect(x + 3, y + 4, w, h, 10, 0x07120f88)
    gfx.rrect(x, y, w, h, 10, color or 0x172923f5)
    gfx.rrect(x + 1, y + 1, w - 2, math.min(5, h - 2), 4, 0x9ac79b22)
end

local function drawBuildingIcon(definition, x, y, size)
    local texture = getBuildingTexture(definition.id, 0)
    gfx.rrect(x, y, size, size, 4, 0x152820ff)
    if texture then
        local footprint = definition.size or { w = 1, h = 1 }
        local aspect = (footprint.w or 1) / (footprint.h or 1)
        local drawW, drawH = size, size
        if aspect > 1 then
            drawH = size / aspect
        else
            drawW = size * aspect
        end
        gfx.sprite(texture, x + (size - drawW) * 0.5, y + (size - drawH) * 0.5,
            drawW, drawH, 0xffffffff)
    else
        gfx.rrect(x + 1, y + 1, size - 2, size - 2, 3, definition.color)
        local short = definition.short or "?"
        local textSize = if size < 24 then 6 else 7
        local tw, th = gfx.measure(short, textSize)
        drawText(short, x + (size - tw) * 0.5, y + (size - th) * 0.5, textSize, 0xffffffff)
    end
end

local function button(x, y, w, h, label, action, style, disabled)
    local bg = style or 0x345b4aff
    if disabled then bg = 0x303a37ff end
    gfx.rrect(x, y + 2, w, h, 7, 0x07120f88)
    gfx.rrect(x, y, w, h, 7, bg)
    gfx.rrect(x + 1, y + 1, w - 2, 3, 3, 0xffffff22)
    local size = if w < 68 then 8 else if w < 100 then 10 else 12
    local tw, th = gfx.measure(label, size)
    drawText(label, x + (w - tw) * 0.5, y + (h - th) * 0.5, size, if disabled then 0x9aa7a0ff else 0xf0f6eeff)
    if action then
        uiButtons[#uiButtons + 1] = { x = x, y = y, w = w, h = h, action = action, disabled = disabled == true }
    end
end

local function hitButton(x, y)
    for i = #uiButtons, 1, -1 do
        local b = uiButtons[i]
        if x >= b.x and y >= b.y and x <= b.x + b.w and y <= b.y + b.h then
            if not b.disabled then b.action() end
            return true
        end
    end
    return false
end

local function drawBackdrop()
    gfx.clear(0x0d1918ff)
    for i = 0, 8 do
        local shade = 20 + i * 3
        gfx.rect(0, i * H / 9, W, H / 9 + 1, gfx.rgba(shade, shade + 15, shade + 12))
    end
    for i = 1, 24 do
        local x = (i * 137 + 29) % math.max(W, 1)
        local y = (i * 83 + 61) % math.max(H, 1)
        gfx.circle(x, y, 1 + (i % 3), 0x9dd49b22)
    end
end

local function drawMenu()
    drawBackdrop()
    -- Large decorative conveyor motif.
    gfx.rrect(W * 0.58, H * 0.16, W * 0.34, H * 0.64, 18, 0x1b3830dd)
    for i = 0, 5 do
        local x = W * 0.62 + i * W * 0.047
        gfx.rrect(x, H * 0.43, 31, 112, 7, 0x44645aff)
        gfx.circle(x + 15, H * 0.47, 7, 0x9ab6a1ff)
        gfx.line(x + 15, H * 0.58, x + 15, H * 0.68, 3, 0xc2a85cff)
    end
    gfx.circle(W * 0.77, H * 0.34, 35, 0xc78c4aff)
    gfx.circle(W * 0.77, H * 0.34, 19, 0x233a31ff)
    drawText("FACTORY", 48, H * 0.2, 28, 0xd3e8d2ff)
    drawText("FRONTIER", 48, H * 0.28, 28, 0xf0c77aff)
    drawText("BUILD A BETTER FLOW.", 51, H * 0.38, 12, 0xa9c5b2ff)
    drawText("A little grass, a lot of machinery.", 51, H * 0.42, 10, 0x7e9b8aff)
    local bw, bh = math.min(250, W * 0.34), 42
    local x, y = 50, H * 0.53
    button(x, y, bw, bh, "NEW FACTORY", function() newFactory() end, 0x477e5dff)
    button(x, y + 52, bw, bh, "CONTINUE", function()
        if not tryAutosave() then say("No autosave found yet.") end
    end, 0x365a50ff, not storage.get("factory_autosave"))
    button(x, y + 104, bw, bh, "LOAD NAMED SAVE", function()
        refreshSlots()
        selectedSave = 1
        savePage = 1
        savePurpose = "load"
        returnScreen = "menu"
        screen = "saves"
        nameKeyboard = false
    end, 0x365a50ff)
    drawText("1000 x 1000 TILES  /  TOUCH + MOUSE  /  LUAU", 50, H - 31, 8, 0x6f9180ff)
end

local function drawGrassFallback(gx, gy, x, y)
    local n = math.abs(gx * 73856093 + gy * 19349663) % 4
    local colors = { 0x4b8053ff, 0x52895aff, 0x47794eff, 0x56875aff }
    gfx.rect(x, y, TILE + 1, TILE + 1, colors[n + 1])
    if (gx * 7 + gy * 13) % 5 == 0 then
        gfx.line(x + 3, y + 12, x + 6, y + 8, 1, 0x8bb66cff)
        gfx.line(x + 6, y + 8, x + 9, y + 11, 1, 0x8bb66cff)
    end
    if (gx * 3 + gy * 11) % 7 == 0 then
        gfx.circle(x + 11, y + 5, 1, 0xb0c47bff)
    end
end

local function drawTerrain()
    local halfW, halfH = W / camera.zoom * 0.5, H / camera.zoom * 0.5
    local minX = math.max(0, math.floor((camera.x - halfW) / TILE) - 1)
    local minY = math.max(0, math.floor((camera.y - halfH) / TILE) - 1)
    local maxX = math.min(MAP_W - 1, math.floor((camera.x + halfW) / TILE) + 1)
    local maxY = math.min(MAP_H - 1, math.floor((camera.y + halfH) / TILE) + 1)

    -- Group each grass texture into one consecutive run so the renderer can
    -- batch large visible areas instead of switching textures every tile.
    for gy = minY, maxY do
        for gx = minX, maxX do
            local n = math.abs(gx * 73856093 + gy * 19349663) % 4 + 1
            if not grass[n] then
                drawGrassFallback(gx, gy, gx * TILE, gy * TILE)
            end
        end
    end
    for variant = 1, 4 do
        local texture = grass[variant]
        if texture then
            for gy = minY, maxY do
                for gx = minX, maxX do
                    local n = math.abs(gx * 73856093 + gy * 19349663) % 4 + 1
                    if n == variant then
                        gfx.sprite(texture, gx * TILE, gy * TILE, TILE, TILE, 0xf5fff0ff)
                    end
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
        if (sourcePort.channel or "item") == "item" then
            local port = orientedPort(building, sourcePort)
            local dx, dy = directionDelta(port.side)
            local cx = (port.gx + 0.5) * TILE
            local cy = (port.gy + 0.5) * TILE
            local edgeX = cx + dx * (TILE * 0.34)
            local edgeY = cy + dy * (TILE * 0.34)
            local color = if port.role == "input" then 0x65d8caff else 0xffb36aff
            gfx.line(cx, cy, edgeX, edgeY, 2, color)
            gfx.circle(edgeX, edgeY, 4.2, 0x13231dff)
            gfx.circle(edgeX, edgeY, 2.7, color)
        end
    end
end

local function drawWireNetwork()
    local byId = {}
    for _, building in ipairs(buildings) do byId[building.id] = building end
    for _, wire in ipairs(wires) do
        local a, b = byId[wire.a], byId[wire.b]
        if a and b then
            local ax, ay = buildingCenter(a)
            local bx, by = buildingCenter(b)
            local utilization = (wire.lastW or 0) / math.max(1, wire.maxW or 1800)
            local cableColor = if utilization >= 0.90 then 0xff8a68ff elseif utilization >= 0.65 then 0xf0cb70ff else 0x7fd9b8ff
            gfx.line(ax, ay, bx, by, 4, 0x17231fff)
            gfx.line(ax, ay, bx, by, 2.5, cableColor)
            gfx.circle(ax, ay, 3.5, cableColor)
            gfx.circle(bx, by, 3.5, cableColor)
        end
    end
end

local function drawBuilding(b)
    local x, y = b.gx * TILE, b.gy * TILE
    local width, height = footprintSize(b.type, b.dir)
    local pixelW, pixelH = width * TILE, height * TILE
    local d = def(b.type)
    local machine = d.machine
    local texture = getBuildingTexture(b.type, b.dir)
    if texture then
        gfx.sprite(texture, x, y, pixelW, pixelH, 0xffffffff)
    else
        gfx.rrect(x + 2, y + 4, pixelW - 4, pixelH - 4, 6, 0x13251d99)
        gfx.rrect(x + 2, y + 1, pixelW - 4, pixelH - 4, 6, d.color)
        gfx.rrect(x + 5, y + 4, pixelW - 10, 5, 2, 0xffffff38)
        gfx.rrect(x + 5, y + 12, pixelW - 10, math.max(5, pixelH - 18), 4, 0x17272299)

        local cx, cy = x + pixelW * 0.5, y + pixelH * 0.5
        if machine == "belt" then
            local dx, dy = directionVector(b.dir)
            local len = math.min(pixelW, pixelH) * 0.30
            gfx.line(cx - dx * len, cy - dy * len, cx + dx * len, cy + dy * len, 3, 0xaac2b8ff)
            local px, py = -dy, dx
            gfx.line(cx + dx * len, cy + dy * len, cx + dx * (len - 6) + px * 5, cy + dy * (len - 6) + py * 5, 2, 0xe9eee4ff)
            gfx.line(cx + dx * len, cy + dy * len, cx + dx * (len - 6) - px * 5, cy + dy * (len - 6) - py * 5, 2, 0xe9eee4ff)
        elseif machine == "pipe" then
            gfx.line(x + 4, cy, x + pixelW - 4, cy, 7, 0x415c5aff)
            gfx.line(cx, y + 4, cx, y + pixelH - 4, 7, 0x415c5aff)
            gfx.circle(cx, cy, 5, 0xa7b9aaff)
        elseif machine == "splitter" then
            gfx.circle(cx, cy, 7, 0xe5c76cff)
            for _, sourcePort in ipairs(d.ports or {}) do
                if sourcePort.role == "output" then
                    local port = orientedPort(b, sourcePort)
                    local dx, dy = directionDelta(port.side)
                    gfx.line(cx, cy, cx + dx * 13, cy + dy * 13, 3, 0xe5c76cff)
                end
            end
        elseif machine == "producer" then
            gfx.circle(cx, cy, math.min(pixelW, pixelH) * 0.23, 0x9eb78aff)
            gfx.circle(cx, cy, math.min(pixelW, pixelH) * 0.09, 0x263a2eff)
            gfx.line(cx, y + 5, cx, cy - 7, 3, 0xe0c47aff)
        elseif machine == "generator" then
            gfx.rrect(cx - 13, cy - 11, 26, 22, 4, 0x513d32ff)
            gfx.circle(cx, cy, 7, 0xf0c078ff)
            gfx.circle(cx, cy, 3, 0x583a27ff)
            gfx.line(cx - 16, cy + 14, cx + 16, cy + 14, 3, 0xdbc09aff)
        elseif machine == "solar" then
            for row = 0, 1 do
                for col = 0, 2 do
                    gfx.rrect(x + 5 + col * (pixelW - 14) / 3, y + 7 + row * (pixelH - 17) / 2,
                        (pixelW - 19) / 3, (pixelH - 19) / 2, 2, 0x386d91ff)
                end
            end
            gfx.line(cx, y + 4, cx, y + pixelH - 4, 2, 0xe4d58eff)
        elseif machine == "battery" then
            gfx.rrect(cx - 13, cy - 10, 26, 20, 4, 0x4a7770ff)
            gfx.rect(cx - 4, cy - 14, 8, 4, 0xb3c9baff)
            local capacity = def(b.type).power.storageJ or 1
            local charge = clamp((b.energyJ or 0) / capacity, 0, 1)
            gfx.rect(cx - 9, cy - 5, 18 * charge, 10, 0x91dfb4ff)
        elseif machine == "recipe" then
            gfx.circle(cx, cy, math.min(pixelW, pixelH) * 0.22, 0x9bb4baff)
            gfx.circle(cx, cy, math.min(pixelW, pixelH) * 0.09, 0x263e50ff)
            gfx.ring(cx, cy, math.min(pixelW, pixelH) * 0.31, 2, 0xd4e4e9bb)
        elseif machine == "seller" then
            drawText("$", cx - 5, cy - 10, 19, 0xa9e2b8ff)
        elseif machine == "lab" then
            gfx.circle(cx, cy, math.min(pixelW, pixelH) * 0.23, 0x9a88c5ff)
            gfx.ring(cx, cy, math.min(pixelW, pixelH) * 0.34, 1, 0xd4cbf5ff)
            gfx.circle(cx, cy, math.min(pixelW, pixelH) * 0.09, 0x3d3658ff)
        elseif machine == "router" then
            for row = 1, 4 do
                local yy = y + (row - 0.5) * (pixelH / 4)
                gfx.line(x + 7, yy, x + pixelW - 7, yy, 2, 0xd6c98aff)
                gfx.circle(x + pixelW - 9, yy, 2.4, 0xffd18aff)
            end
        end
    end

    if not texture and camera.zoom > 0.62 then
        local labelSize = if pixelW >= 90 then 8 else 6
        drawText(d.short, x + 5, y + pixelH - 12, labelSize, 0xf0f6ecdd)
    end

    local power = d.power or {}
    if (power.demandW or 0) > 0 or power.generateW or power.storageJ then
        local statusColor = if (power.demandW or 0) > 0 and (b.powerRatio or 0) < 0.99 then 0xff805fff else 0x83dfb2ff
        gfx.circle(x + pixelW - 5, y + 5, 3.2, 0x142018ff)
        gfx.circle(x + pixelW - 5, y + 5, 2.1, statusColor)
    end
    if selectedBuilding == b.id or currentTool == "wire" then drawPortMarkers(b) end

    if selectedBuilding == b.id then
        gfx.line(x + 1, y + 1, x + pixelW - 1, y + 1, 2, 0xffe49aff)
        gfx.line(x + 1, y + pixelH - 1, x + pixelW - 1, y + pixelH - 1, 2, 0xffe49aff)
        gfx.line(x + 1, y + 1, x + 1, y + pixelH - 1, 2, 0xffe49aff)
        gfx.line(x + pixelW - 1, y + 1, x + pixelW - 1, y + pixelH - 1, 2, 0xffe49aff)
    end
end

local function drawItems()
    for _, item in ipairs(items) do
        local dx, dy = directionVector(item.dir)
        local x = (item.gx + 0.5 + dx * item.progress) * TILE
        local y = (item.gy + 0.5 + dy * item.progress) * TILE
        local color = if item.kind == "ore" then 0xc78b4aff elseif item.kind == "plate" then 0xb9c5c2ff elseif item.kind == "slag" then 0x716b68ff else 0xe2bd55ff
        gfx.rrect(x - 5, y - 5, 10, 10, 3, 0x142018ff)
        gfx.rrect(x - 4, y - 4, 8, 8, 2, color)
        gfx.circle(x - 1, y - 2, 1, 0xffffff88)
    end
end

local function drawCloudAndBloom()
    if not shaderClouds then return end
    gfx.use_shader(shaderClouds)
    gfx.rect(camera.x - W / camera.zoom * 0.5, camera.y - H / camera.zoom * 0.5, W / camera.zoom, H / camera.zoom, 0xffffffff)
    gfx.use_shader()
end

local function drawGameWorld()
    gfx.camera(camera.x, camera.y, camera.zoom)
    drawTerrain()
    drawCloudAndBloom()
    drawWireNetwork()
    for _, b in ipairs(buildings) do drawBuilding(b) end
    drawItems()
    if currentTool == "build" and selectedBuild and countInventory(selectedBuild) > 0 then
        local pointerX = gesture and gesture.lastX or W * 0.5
        local pointerY = gesture and gesture.lastY or H * 0.5
        local px, py = worldPoint(pointerX, pointerY)
        local gx, gy = math.floor(px / TILE), math.floor(py / TILE)
        local valid = canPlaceBuilding(selectedBuild, gx, gy, buildRotation)
        local ghostWidth, ghostHeight = footprintSize(selectedBuild, buildRotation)
        local ghostColor = valid and 0x79dca15a or 0xe75d5d66
        local previewTexture = getBuildingTexture(selectedBuild, buildRotation)
        if previewTexture then
            gfx.sprite(previewTexture, gx * TILE, gy * TILE, ghostWidth * TILE, ghostHeight * TILE, 0xc8ffffff)
            gfx.rrect(gx * TILE + 1, gy * TILE + 1, ghostWidth * TILE - 2, ghostHeight * TILE - 2, 4, ghostColor)
        else
            gfx.rrect(gx * TILE + 2, gy * TILE + 2, ghostWidth * TILE - 4, ghostHeight * TILE - 4, 5, ghostColor)
        end
        if camera.zoom > 0.45 then
            drawPortMarkers({ type = selectedBuild, gx = gx, gy = gy, dir = buildRotation })
        end
    end
    if wireStart then
        for _, b in ipairs(buildings) do
            if b.id == wireStart then
                local wx, wy = buildingCenter(b)
                gfx.circle(wx, wy, 13, 0xffe18a66)
            end
        end
    end
    gfx.camera_reset()
end

local function drawTopHud()
    gfx.rect(0, 0, W, 42, 0x12241ff2)
    gfx.rect(0, 41, W, 2, 0x8cb58c88)
    drawText("FACTORY FRONTIER", 12, 8, 12, 0xd5ead5ff)
    drawText("$ " .. tostring(math.floor(money)), W * 0.42, 8, 14, 0xffd78aff)
    drawText("RP " .. tostring(math.floor(rp)), W * 0.60, 9, 13, 0xb8b0f4ff)
    drawText("GRID " .. math.floor(powerSummary.servedW) .. "/" .. math.floor(powerSummary.demandW) .. " W", W * 0.73, 8, 8, 0x9edbd0ff)
    if currentTool == "build" then
        drawText("PLACE " .. sizeLabel(def(selectedBuild), buildRotation) .. " / " .. ({ "E", "S", "W", "N" })[buildRotation + 1],
            12, 29, 6, 0x9dc5a9ff)
    end
end

local function drawToolDrawer()
    if currentTool ~= "build" then return end
    local owned = {}
    for _, definition in ipairs(BUILDINGS) do
        if isUnlocked(definition) and countInventory(definition.id) > 0 then
            owned[#owned + 1] = definition
        end
    end
    local perPage = 6
    local pageCount = math.max(1, math.ceil(#owned / perPage))
    buildInventoryPage = clamp(buildInventoryPage, 1, pageCount)
    local x, y, w, h = 10, 52, 184, 250
    panel(x, y, w, h, 0x172922f2)
    drawText("BUILD INVENTORY", x + 12, y + 10, 9, 0xe3eedfff)
    if #owned == 0 then
        drawText("EMPTY SITE", x + 12, y + 45, 9, 0xf0d99eff)
        drawText("Open SHOP to buy your first", x + 12, y + 63, 7, 0xa9c3b1ff)
        drawText("generator and building parts.", x + 12, y + 75, 7, 0xa9c3b1ff)
    end
    local first = (buildInventoryPage - 1) * perPage + 1
    local shown = 0
    for index = first, math.min(#owned, first + perPage - 1) do
        local definition = owned[index]
        shown += 1
        local buildingID, buildingName = definition.id, definition.name
        local by = y + 29 + (shown - 1) * 26
        local active = selectedBuild == buildingID
        local label = buildingName .. "  " .. sizeLabel(definition, buildRotation) .. "  x" .. countInventory(buildingID)
        button(x + 8, by, w - 16, 22, "", function()
            selectedBuild = buildingID
            selectedBuilding = nil
            say(buildingName .. " selected (" .. sizeLabel(definition, buildRotation) .. ")")
        end, active and 0x597e58ff or 0x304b42ff)
        drawBuildingIcon(definition, x + 11, by + 2, 18)
        drawText(label, x + 34, by + 7, 6, 0xf0f6eeff)
    end
    if shown == 0 and #owned > 0 then drawText("No unlocked stock.", x + 12, y + 47, 8, 0xa5b8aaff) end
    button(x + 8, y + 190, 93, 25, "ROTATE >", function()
        buildRotation = (buildRotation + 1) % 4
        say("Build rotation: " .. ({ "East", "South", "West", "North" })[buildRotation + 1]
            .. " / " .. sizeLabel(def(selectedBuild), buildRotation))
    end, 0x536c57ff)
    button(x + 106, y + 190, 31, 25, "<", function() buildInventoryPage = math.max(1, buildInventoryPage - 1) end, 0x304b42ff, buildInventoryPage <= 1)
    button(x + 142, y + 190, 31, 25, ">", function() buildInventoryPage = math.min(pageCount, buildInventoryPage + 1) end, 0x304b42ff, buildInventoryPage >= pageCount)
    drawText("PAGE " .. buildInventoryPage .. "/" .. pageCount .. "   PORTS: IN / OUT", x + 11, y + 224, 6, 0x9bb5a4ff)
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
    if not valid then say("Cannot rotate: the new footprint is blocked.") return end
    b.dir = nextDirection
    rebuildLookup()
    say("Direction: " .. ({ "East", "South", "West", "North" })[b.dir + 1]
        .. " / " .. sizeLabel(def(b.type), b.dir))
end

local function upgradeSelected()
    local b = findSelected()
    if not b then return end
    if b.level >= 3 then say("Maximum upgrade level reached.") return end
    local cost = math.floor(def(b.type).cost * (0.62 + b.level * 0.48))
    if money < cost then say("Not enough Money.") return end
    money -= cost
    b.level += 1
    say(def(b.type).name .. " upgraded to level " .. b.level)
end

local function drawInspector()
    local b = findSelected()
    if not b or currentTool ~= "inspect" and currentTool ~= "edit" then return end
    local x, y, w, h = W - 238, 52, 228, 278
    local definition = def(b.type)
    panel(x, y, w, h, 0x172922f5)
    drawText(currentTool == "edit" and "EDIT BUILDING" or "INSPECTOR", x + 12, y + 9, 9, 0xe3eedfff)
    drawText(definition.name, x + 12, y + 27, 11, 0xf1d59bff)
    drawText("Tile " .. b.gx .. ", " .. b.gy .. "   " .. sizeLabel(definition, b.dir), x + 12, y + 44, 7, 0xb7c9bcff)
    drawText("Facing " .. ({ "EAST", "SOUTH", "WEST", "NORTH" })[b.dir + 1]
        .. "  |  L" .. b.level .. "/3  |  Made " .. tostring(b.produced or 0), x + 12, y + 58, 7, 0xb7c9bcff)
    drawText("PORT MANIFOLD  " .. portCount(definition, "input") .. " IN / " .. portCount(definition, "output") .. " OUT", x + 12, y + 75, 7, 0x9ed8caff)
    local shownPorts = 0
    for _, sourcePort in ipairs(definition.ports or {}) do
        if shownPorts < 5 then
            local port = orientedPort(b, sourcePort)
            local sideName = ({ "E", "S", "W", "N" })[port.side + 1]
            local role = if port.role == "input" then "IN " else "OUT"
            local color = if port.role == "input" then 0x75d7c8ff else 0xffb47aff
            local accepts = port.source.accepts and table.concat(port.source.accepts, "/") or "any"
            drawText(role .. " " .. port.id .. "  " .. accepts .. "  @" .. port.gx .. "," .. port.gy .. " " .. sideName,
                x + 14, y + 91 + shownPorts * 12, 6, color)
            shownPorts += 1
        end
    end
    local totalPorts = #(definition.ports or {})
    if totalPorts > shownPorts then
        drawText("+ " .. (totalPorts - shownPorts) .. " more ports", x + 14, y + 91 + shownPorts * 12, 6, 0xa8b8aaff)
    end
    if definition.machine == "recipe" then
        local parts = {}
        for itemKind, count in pairs(b.buffers or {}) do
            if count > 0 then parts[#parts + 1] = itemKind .. " x" .. count end
        end
        drawText("INPUT BUFFER: " .. (#parts > 0 and table.concat(parts, ", ") or "empty"), x + 12, y + 154, 6, 0xd6c6f4ff)
        drawText("Cycle: " .. string.format("%.1fs", definition.recipe.seconds or 1), x + 12, y + 166, 6, 0xb7c9bcff)
    end
    local power = definition.power or {}
    if power.generateW then
        drawText("GENERATION  " .. math.floor(powerOutputFor(b, 0)) .. " W", x + 12, y + 181, 7, 0xf4d17dff)
    elseif power.storageJ then
        drawText("STORAGE  " .. string.format("%.2f / %.2f MJ", (b.energyJ or 0) / 1000000, power.storageJ / 1000000), x + 12, y + 181, 6, 0x8edbd0ff)
    elseif power.demandW then
        drawText("LOAD  " .. power.demandW .. " W  |  " .. math.floor((b.powerRatio or 0) * 100) .. "%  |  PRI " .. (power.priority or 1), x + 12, y + 181, 6, (b.powerRatio or 0) >= 0.99 and 0x8edbd0ff or 0xffa07dff)
    end
    button(x + 9, y + 215, 98, 24, "ROTATE -90", function() rotateSelected(-1) end, 0x4b6256ff)
    button(x + 113, y + 215, 106, 24, "ROTATE +90", function() rotateSelected(1) end, 0x4b6256ff)
    local cost = math.floor(definition.cost * (0.62 + b.level * 0.48))
    button(x + 9, y + 245, w - 18, 25, b.level >= 3 and "MAX LEVEL" or ("UPGRADE  $" .. cost), function() upgradeSelected() end, 0x725c37ff, b.level >= 3 or money < cost)
end

local function drawBottomTools()
    local labels = {
        { "BUILD", "build" }, { "DELETE", "delete" }, { "WIRE", "wire" },
        { "EDIT", "edit" }, { "INSPECT", "inspect" }, { "GRID", "power" },
        { "SHOP", "shop" }, { "RESEARCH", "research" }, { "SAVES", "saves" }, { "MENU", "menu" },
    }
    local margin, gap = 8, 5
    local bw = (W - margin * 2 - gap * (#labels - 1)) / #labels
    local y, h = H - 48, 39
    for i, entry in ipairs(labels) do
        local actionName = entry[2]
        local x = margin + (i - 1) * (bw + gap)
        local isTool = actionName == currentTool
        button(x, y, bw, h, entry[1], function()
            local action = actionName
            if action == "power" then
                returnScreen = "game"
                screen = "power"
            elseif action == "shop" or action == "research" or action == "saves" or action == "menu" then
                if action == "saves" then
                    refreshSlots()
                    returnScreen = "game"
                    savePurpose = "save"
                    saveName = "Factory " .. tostring(#slots + 1)
                    selectedSave = 1
                    savePage = 1
                    screen = "saves"
                    nameKeyboard = false
                elseif action == "menu" then
                    saveFactory("Autosave", true)
                    screen = "menu"
                else
                    screen = action
                end
            else
                currentTool = action
                selectedBuilding = nil
                wireStart = nil
                moveBuildingId = nil
                if action == "build" then
                    buildInventoryPage = 1
                    for _, d in ipairs(BUILDINGS) do
                        if isUnlocked(d) and countInventory(d.id) > 0 then selectedBuild = d.id break end
                    end
                end
            end
        end, isTool and 0x658657ff or 0x304a41ff)
    end
end

local function drawZoomControls()
    local x, y = W - 43, H * 0.42
    button(x, y, 34, 32, "+", function() camera.zoom = math.min(2.6, camera.zoom * 1.18); clampCamera() end, 0x496d55ff)
    button(x, y + 38, 34, 32, "-", function() camera.zoom = math.max(0.35, camera.zoom / 1.18); clampCamera() end, 0x496d55ff)
    button(x, y + 76, 34, 32, "1:1", function() camera.zoom = 1; clampCamera() end, 0x3c594aff)
end

local function drawGame()
    gfx.clear(0x13231dff)
    drawGameWorld()
    drawTopHud()
    drawToolDrawer()
    drawInspector()
    drawZoomControls()
    drawBottomTools()
    if toast.time > 0 then
        local tw = gfx.measure(toast.text, 9)
        panel((W - tw - 28) * 0.5, 50, tw + 28, 28, 0x14251ff0)
        drawText(toast.text, (W - tw) * 0.5, 59, 9, 0xf3f4eaff)
    end
    if currentTool == "wire" then
        drawText(wireStart and "WIRE: TAP THE SECOND BUILDING" or "WIRE: TAP A BUILDING TO START", 12, H - 62, 8, 0xffe5a0ff)
    elseif currentTool == "edit" and moveBuildingId then
        drawText("MOVE: TAP AN EMPTY TILE", 12, H - 62, 8, 0xffe5a0ff)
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

local function drawPowerDashboard()
    drawBackdrop()
    panel(24, 20, W - 48, H - 40, 0x172922f5)
    drawText("ELECTRICAL GRID CONTROL", 46, 36, 17, 0xe4edddff)
    drawText("Live network balance · joules are stored energy, watts are power flow", 48, 60, 7, 0xa7c0adff)

    local cardY, cardH, gap = 82, 70, 10
    local cardW = (W - 112) / 4
    local cards = {
        { "GENERATION", formatPower(powerSummary.generationW), 0xf4d17dff },
        { "CONSUMPTION", formatPower(powerSummary.demandW), 0xc4d8e5ff },
        { "DELIVERED", formatPower(powerSummary.servedW), 0x8edbd0ff },
        { "BATTERY STORAGE", formatEnergy(powerSummary.storedJ), 0xb8b0f4ff },
    }
    for i, card in ipairs(cards) do
        local x = 46 + (i - 1) * (cardW + gap)
        panel(x, cardY, cardW, cardH, 0x253e35f5)
        drawText(card[1], x + 10, cardY + 10, 6, 0xa9c3b1ff)
        drawText(card[2], x + 10, cardY + 31, 13, card[3])
    end

    drawText("NETWORKS  " .. tostring(#powerNetworks), 48, 169, 9, 0xe4edddff)
    drawText("CABLES ARE 1.8 kW EACH · 98.5% NOMINAL EFFICIENCY · CONNECT WITH WIRE TOOL", 48, 185, 6, 0xa7c0adff)
    local rowY, rowH = 202, 35
    local maxRows = math.max(1, math.floor((H - 270) / rowH))
    if #powerNetworks == 0 then
        drawText("No buildings in the factory yet. Buy a generator, then connect it to machines with WIRE.", 54, rowY + 15, 8, 0xb8cbbdff)
    else
        for i, network in ipairs(powerNetworks) do
            if i > maxRows then break end
            local y = rowY + (i - 1) * rowH
            panel(46, y, W - 92, rowH - 3, 0x223a32f5)
            local ratio = if network.demandW > 0 then network.servedW / network.demandW else 1
            local status = if network.outageCount > 0 then "BROWNOUT" elseif network.demandW == 0 then "IDLE" else "ONLINE"
            local statusColor = if network.outageCount > 0 then 0xffa07dff elseif network.demandW == 0 then 0xb8cbbdff else 0x8edbd0ff
            drawText("NETWORK " .. i .. "  " .. status, 56, y + 5, 7, statusColor)
            drawText(formatPower(network.generationW) .. " GEN  /  " .. formatPower(network.demandW) .. " LOAD  /  " .. math.floor(ratio * 100) .. "%", 190, y + 5, 7, 0xe0e8ddff)
            local cableCap = if network.capacityW == math.huge then "LOCAL" else formatPower(network.capacityW)
            drawText(tostring(network.buildings) .. " buildings · " .. tostring(network.cables) .. " cables · " .. cableCap .. " capacity · " .. string.format("%.1f%% eff", network.efficiency * 100) .. " · " .. formatEnergy(network.storageJ) .. " stored · " .. formatPower(network.lossW) .. " loss", 56, y + 18, 6, 0xa7c0adff)
        end
        if #powerNetworks > maxRows then
            drawText("+ " .. (#powerNetworks - maxRows) .. " more networks", 54, rowY + maxRows * rowH + 4, 7, 0xa7c0adff)
        end
    end
    local solar = math.floor(solarFactor() * 100)
    drawText("DAYLIGHT  " .. solar .. "%   |   GRID LOSSES  " .. formatPower(powerSummary.lossW) .. "   |   PRIORITY-BASED LOAD SHEDDING", 48, H - 75, 7, 0xd4c18fff)
    button(48, H - 53, 132, 30, "BACK TO FACTORY", function() screen = "game" end, 0x3e6650ff)
end

local function drawShop()
    drawBackdrop()
    panel(24, 24, W - 48, H - 48, 0x172922f5)
    drawText("BUILDING SHOP", 48, 42, 18, 0xe4edddff)
    drawText("Buy structures into inventory. Footprints and port layouts are shown on each card.", 50, 66, 7, 0xa7c0adff)
    drawText("AVAILABLE  $" .. money, W - 170, 46, 9, 0xffd68aff)
    local cols = if #BUILDINGS > 10 then 3 else 2
    local rows = math.ceil(#BUILDINGS / cols)
    local startY = 88
    local rowGap = math.min(82, math.max(60, (H - 100 - startY) / rows))
    local cardH = rowGap - 5
    local cardGap = if cols == 3 then 12 else 24
    local cardW = (W - 126 - cardGap * (cols - 1)) / cols
    for i, definition in ipairs(BUILDINGS) do
        local buildingID, buildingName, buildingCost, buildingTech = definition.id, definition.name, definition.cost, definition.tech
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local x = 48 + col * (cardW + cardGap)
        local y = startY + row * rowGap
        panel(x, y, cardW, cardH, 0x263e35f5)
        local iconSize = math.min(38, cardH - 18)
        drawBuildingIcon(definition, x + 8, y + 8, iconSize)
        local textX = x + iconSize + 16
        drawText(buildingName, textX, y + 7, 8, 0xe5eddfff)
        local power = definition.power or {}
        local powerLabel = if power.generateW then formatPower(power.generateW) .. " GEN"
            elseif power.demandW then power.demandW .. " W LOAD"
            elseif power.storageJ then formatEnergy(power.storageJ)
            else "NO GRID"
        drawText("$" .. buildingCost .. "  " .. sizeLabel(definition) .. "  "
            .. portCount(definition, "input") .. "I/" .. portCount(definition, "output") .. "O  " .. powerLabel .. "  Stock " .. countInventory(buildingID),
            textX, y + 23, 6, 0xf0cf8bff)
        local locked = not isUnlocked(definition)
        local buttonY = y + cardH - 23
        button(x + cardW - 82, buttonY, 72, 19, locked and "LOCKED" or "BUY", function()
            if money < buildingCost then say("Not enough Money.") return end
            money -= buildingCost
            inventory[buildingID] = countInventory(buildingID) + 1
            say(buildingName .. " added to inventory")
        end, 0x4b7956ff, locked or money < definition.cost)
        if locked and cardH >= 62 then drawText("Requires " .. (buildingTech or "research"), textX, y + cardH - 15, 6, 0xc2b7e8ff) end
    end
    button(48, H - 77, 130, 30, "BACK TO FACTORY", function() screen = "game" end, 0x3e6650ff)
end

local function drawResearch()
    drawBackdrop()
    panel(24, 24, W - 48, H - 48, 0x172922f5)
    drawText("RESEARCH TREE", 48, 42, 18, 0xe4edddff)
    drawText("Spend RP to unlock new machines, larger footprints and advanced port layouts.", 50, 66, 7, 0xa7c0adff)
    drawText("AVAILABLE  " .. tostring(rp) .. " RP", W - 170, 46, 9, 0xc7bbffff)
    local cols = 2
    local rows = math.ceil(#TECH / cols)
    local cardW = (W - 126) / cols
    local cardH = math.min(113, math.max(72, (H - 190) / rows - 8))
    local rowGap = cardH + 8
    for i, tech in ipairs(TECH) do
        local techID, techName, techCost, techRequires = tech.id, tech.name, tech.cost, tech.requires
        local techUnlocks = tech.unlocks
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local x = 48 + col * (cardW + 24)
        local y = 88 + row * rowGap
        local done = unlocked[techID] == true
        local prereq = not techRequires or unlocked[techRequires] == true
        panel(x, y, cardW, cardH, done and 0x294c3bf5 or 0x263e35f5)
        drawText("TIER " .. tech.tier, x + 11, y + 7, 6, 0xe0c98dff)
        drawText(techName, x + 11, y + 19, 9, 0xe5eddfff)
        drawText(tech.desc, x + 11, y + 34, 6, 0xb9cbbdff)
        drawText("Unlocks: " .. def(techUnlocks).name .. " (" .. sizeLabel(def(techUnlocks)) .. ")", x + 11, y + 47, 6, 0xa6c5b0ff)
        local buttonY = y + cardH - 25
        button(x + cardW - 112, buttonY, 100, 20, done and "UNLOCKED" or ("RESEARCH " .. techCost .. " RP"), function()
            if rp < techCost then say("Not enough Research Points.") return end
            if not prereq then say("Research the prerequisite first.") return end
            rp -= techCost
            unlocked[techID] = true
            say(techName .. " researched!")
        end, done and 0x4d7955ff or 0x635a91ff, done or not prereq or rp < tech.cost)
        if techRequires then drawText("Requires " .. techRequires, x + 11, buttonY + 6, 6, 0xb9b3e5ff) end
    end
    button(48, H - 77, 130, 30, "BACK TO FACTORY", function() screen = "game" end, 0x3e6650ff)
end

local function appendName(char)
    if #saveName < 22 then saveName = saveName .. char end
end

local function drawSaveScreen()
    drawBackdrop()
    panel(20, 20, W - 40, H - 40, 0x172922f5)
    drawText(savePurpose == "save" and "FACTORY SAVES / SAVE MANAGER" or "LOAD A FACTORY", 42, 37, 17, 0xe4edddff)
    drawText("Named saves are stored on this device.", 44, 62, 8, 0xa7c0adff)
    local leftX, leftY, leftW = 42, 88, math.min(340, W * 0.38)
    panel(leftX, leftY, leftW, H - 158, 0x223b32ff)
    drawText("SAVED FACTORIES", leftX + 12, leftY + 11, 9, 0xe3eddfff)
    if #slots == 0 then
        drawText("No named saves yet.", leftX + 14, leftY + 45, 8, 0xa5b8aaff)
        drawText("Start a factory, then save it here.", leftX + 14, leftY + 60, 7, 0x91aa9aff)
    else
        local totalPages = math.max(1, math.ceil(#slots / 8))
        savePage = clamp(savePage, 1, totalPages)
        local firstSlot = (savePage - 1) * 8 + 1
        local lastSlot = math.min(#slots, firstSlot + 7)
        for i = firstSlot, lastSlot do
            local slot = slots[i]
            local saveIndex, saveTitle = i, slot.name
            local y = leftY + 31 + (i - firstSlot) * 36
            button(leftX + 8, y, leftW - 16, 30, (i == selectedSave and "> " or "  ") .. saveTitle, function()
                selectedSave = saveIndex
                saveName = saveTitle
            end, i == selectedSave and 0x5a8058ff or 0x344e43ff)
        end
        local pageY = H - 93
        button(leftX + 8, pageY, 54, 23, "PREV", function()
            savePage = math.max(1, savePage - 1)
            selectedSave = (savePage - 1) * 8 + 1
        end, 0x3b5749ff, savePage <= 1)
        drawText("PAGE " .. savePage .. " / " .. totalPages, leftX + 78, pageY + 7, 7, 0xa8bdadff)
        button(leftX + leftW - 62, pageY, 54, 23, "NEXT", function()
            savePage = math.min(totalPages, savePage + 1)
            selectedSave = (savePage - 1) * 8 + 1
        end, 0x3b5749ff, savePage >= totalPages)
    end
    local rx, rw = leftX + leftW + 20, W - (leftX + leftW + 62)
    panel(rx, leftY, rw, 104, 0x223b32ff)
    drawText("SAVE NAME", rx + 12, leftY + 11, 9, 0xe3eddfff)
    gfx.rrect(rx + 10, leftY + 31, rw - 20, 31, 5, 0x0f1f1aff)
    drawText(saveName .. (nameKeyboard and "_" or ""), rx + 18, leftY + 41, 11, 0xf0d99eff)
    button(rx + 10, leftY + 68, rw - 20, 25, nameKeyboard and "KEYBOARD OPEN" or "EDIT NAME / TOUCH KEYPAD", function() nameKeyboard = not nameKeyboard end, 0x3e6550ff)
    local btnY = leftY + 117
    local gap = 6
    local bw = (rw - gap * 3) / 4
    button(rx, btnY, bw, 34, "SAVE NEW", function()
        if savePurpose == "save" then
            saveFactory(saveName, false)
            refreshSlots()
            selectedSave = 1
            savePage = 1
        else
            say("Open a factory before saving.")
        end
    end, 0x4b7956ff, savePurpose ~= "save")
    button(rx + (bw + gap), btnY, bw, 34, "OVERWRITE", function()
        local slot = slots[selectedSave]
        if slot and savePurpose == "save" then
            saveFactory(slot.name, false)
            saveName = slot.name
            refreshSlots()
        else say("Select a saved factory first.") end
    end, 0x5b6748ff, savePurpose ~= "save" or slots[selectedSave] == nil)
    button(rx + (bw + gap) * 2, btnY, bw, 34, "LOAD", function()
        local slot = slots[selectedSave]
        if slot then loadSave(slot.key) else say("Select a save first.") end
    end, 0x496e64ff, slots[selectedSave] == nil)
    button(rx + (bw + gap) * 3, btnY, bw, 34, "DELETE", function()
        if slots[selectedSave] then deleteSave(selectedSave) else say("Select a save first.") end
    end, 0x754b45ff, slots[selectedSave] == nil)
    if nameKeyboard then
        local chars = { "A","B","C","D","E","F","G","H","I","J","K","L","M","N","O","P","Q","R","S","T","U","V","W","X","Y","Z","SPACE","DEL","DONE" }
        local cols = 6
        local kgap = 4
        local kw = (rw - 10 - kgap * (cols - 1)) / cols
        for i, char in ipairs(chars) do
            local keyChar = char
            local row = math.floor((i - 1) / cols)
            local col = (i - 1) % cols
            local x = rx + 5 + col * (kw + kgap)
            local y = btnY + 45 + row * 34
            if y + 29 < H - 48 then
                button(x, y, kw, 29, keyChar, function()
                    if keyChar == "SPACE" then appendName(" ")
                    elseif keyChar == "DEL" then saveName = string.sub(saveName, 1, math.max(0, #saveName - 1))
                    elseif keyChar == "DONE" then nameKeyboard = false
                    else appendName(keyChar) end
                end, 0x3c574bff)
            end
        end
    end
    button(42, H - 58, 122, 32, "BACK", function()
        nameKeyboard = false
        screen = returnScreen
    end, 0x3e6650ff)
end

local function handleWorldTap(sx, sy)
    local gx, gy = tileAtScreen(sx, sy)
    if not tileInside(gx, gy) then return end
    local b = atTile(gx, gy)
    if currentTool == "build" then
        if moveBuildingId then return end
        placeBuilding(selectedBuild, gx, gy)
    elseif currentTool == "delete" then
        if not b then say("Nothing to remove here.") return end
        for i, candidate in ipairs(buildings) do
            if candidate.id == b.id then table.remove(buildings, i) break end
        end
        inventory[b.type] = countInventory(b.type) + 1
        removeWiresFor(b.id)
        rebuildLookup()
        if selectedBuilding == b.id then selectedBuilding = nil end
        if moveBuildingId == b.id then moveBuildingId = nil end
        say(def(b.type).name .. " returned to inventory")
    elseif currentTool == "wire" then
        if not b then say("Tap a building to connect.") return end
        if not wireStart then
            wireStart = b.id
            say("Select the second building")
        else
            if wireStart == b.id then wireStart = nil return end
            local first
            for _, candidate in ipairs(buildings) do if candidate.id == wireStart then first = candidate break end end
            if first then
                local ax, ay = buildingCenter(first)
                local bx, by = buildingCenter(b)
                local distance = (math.abs(ax - bx) + math.abs(ay - by)) / TILE
                if distance > 24 then say("Cable range is 24 tiles.")
                else
                    local existingIndex = nil
                    for wi, wire in ipairs(wires) do
                        if (wire.a == first.id and wire.b == b.id) or (wire.a == b.id and wire.b == first.id) then existingIndex = wi break end
                    end
                    if existingIndex then
                        table.remove(wires, existingIndex)
                        say("Cable disconnected.")
                    else
                        local cableEfficiency = clamp(0.995 - distance * 0.0004, 0.90, 0.995)
                        wires[#wires + 1] = { a = first.id, b = b.id, maxW = 1800, efficiency = cableEfficiency, lastW = 0 }
                        say("Grid cable connected (1.8 kW; long runs lose more power).")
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
                    rebuildLookup()
                    selectedBuilding = moving.id
                    moveBuildingId = nil
                    say("Building repositioned with its full footprint.")
                else
                    say(reason == "outside map" and "The full footprint must fit inside the map." or "The destination footprint is occupied.")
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

local game = {}

function game.load()
    W, H = gfx.size()
    grass = {
        loadImage("spr/grass_1.png"),
        loadImage("spr/grass_2.png"),
        loadImage("spr/grass_3.png"),
        loadImage("spr/grass_4.png"),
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
    sounds.click = loadSound("snd/ui_click.wav")
    sounds.build = loadSound("snd/build.wav")
    sounds.cash = loadSound("snd/cash.wav")
    local ok, shader = pcall(gfx.shader, [[
fn effect(c: vec4<f32>, f: Frag) -> vec4<f32> {
    let p = f.local * vec2<f32>(11.0, 8.0);
    let field = sin(p.x * 1.20 + f.time * 0.035)
              + cos(p.y * 1.55 - f.time * 0.023)
              + sin((p.x + p.y) * 0.72 + f.time * 0.018);
    let cloud = smoothstep(0.35, 1.75, field);
    let bloomDistance = distance(f.local, vec2<f32>(0.16, 0.12));
    let bloom = 1.0 - smoothstep(0.08, 0.72, bloomDistance);
    let alpha = cloud * 0.22 + bloom * 0.12;
    let shade = mix(vec3<f32>(0.07, 0.12, 0.08), vec3<f32>(1.0, 0.83, 0.52), bloom);
    return vec4<f32>(shade, alpha);
}
]])
    if ok then shaderClouds = shader else log.warn("cloud shader unavailable: " .. tostring(shader)) end
    pcall(function() bgm = Audio.play_music("mus/bgm_normal.wav", { volume = 0.38, fade = 1.5, loop = true }) end)
    refreshSlots()
    saveName = "My Factory"
end

function game.resize()
    W, H = gfx.size()
    clampCamera()
end

function game.pointer(phase, id, x, y)
    if phase == "down" then
        pointers[id] = { x = x, y = y }
        if hitButton(x, y) then
            gesture = nil
            return
        end
        if screen == "game" then
            gesture = { id = id, x = x, y = y, lastX = x, lastY = y, moved = false }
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
                if gesture.moved then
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
        end
        pointers[id] = nil
        local count = 0
        for _ in pairs(pointers) do count += 1 end
        if count < 2 then pinchDistance, pinchCenter = nil, nil end
        if gesture and gesture.id == id then gesture = nil end
    end
end

function game.key(name, down)
    if not down then return end
    if screen == "saves" and nameKeyboard then
        if name == "backspace" then
            saveName = string.sub(saveName, 1, math.max(0, #saveName - 1))
        elseif name == "space" then
            appendName(" ")
        elseif name == "enter" then
            nameKeyboard = false
        elseif string.match(name, "^[a-z0-9]$") then
            appendName(name)
        end
        return
    end
    if name == "escape" then
        if screen == "game" then saveFactory("Autosave", true); screen = "menu"
        elseif screen == "menu" then engine.quit()
        else screen = if screen == "saves" then returnScreen else "game" end
    elseif screen == "game" then
        if name == "b" then currentTool = "build"
        elseif name == "d" then currentTool = "delete"
        elseif name == "w" then currentTool = "wire"
        elseif name == "e" then currentTool = "edit"
        elseif name == "i" then currentTool = "inspect"
        elseif name == "g" then returnScreen = "game"; screen = "power"
        elseif name == "r" then
            if currentTool == "build" then
                buildRotation = (buildRotation + 1) % 4
                say("Build rotation: " .. ({ "East", "South", "West", "North" })[buildRotation + 1]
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
    if screen == "game" or screen == "power" then
        updateFactory(dt)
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
    uiButtons = {}
    if screen == "menu" then
        gfx.clear(0x0d1918ff)
        drawMenu()
    elseif screen == "game" then
        drawGame()
    elseif screen == "shop" then
        gfx.clear(0x0d1918ff)
        drawShop()
    elseif screen == "power" then
        gfx.clear(0x0d1918ff)
        drawPowerDashboard()
    elseif screen == "research" then
        gfx.clear(0x0d1918ff)
        drawResearch()
    elseif screen == "saves" then
        gfx.clear(0x0d1918ff)
        drawSaveScreen()
    end
    if toast.time > 0 and screen ~= "game" then
        local tw = gfx.measure(toast.text, 8)
        panel((W - tw - 24) * 0.5, H - 42, tw + 24, 25, 0x14251ff0)
        drawText(toast.text, (W - tw) * 0.5, H - 34, 8, 0xf3f4eaff)
    end
end

return game
