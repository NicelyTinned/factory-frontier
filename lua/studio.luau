-- A small Studio-like DataModel: Workspace for 2D objects and StarterGui for UI.
local Instance = require("@engine/instance")
local Renderer = require("@engine/renderer")

local Studio = {}
Studio.__index = Studio

function Studio.new()
	local root = Instance.new("DataModel")
	local workspace = Instance.new("Folder", { Name = "Workspace", Parent = root })
	local starter_gui = Instance.new("Folder", { Name = "StarterGui", Parent = root })
	local replicated_storage = Instance.new("Folder", { Name = "ReplicatedStorage", Parent = root })
	local replicated_first = Instance.new("Folder", { Name = "ReplicatedFirst", Parent = root })
	local server_storage = Instance.new("Folder", { Name = "ServerStorage", Parent = root })
	local starter_pack = Instance.new("Folder", { Name = "StarterPack", Parent = root })
	local starter_player = Instance.new("Folder", { Name = "StarterPlayer", Parent = root })
	local players = Instance.new("Folder", { Name = "Players", Parent = root })
	local teams = Instance.new("Folder", { Name = "Teams", Parent = root })
	local lighting = Instance.new("Folder", { Name = "Lighting", Parent = root })
	local sound_service = Instance.new("Folder", { Name = "SoundService", Parent = root })
	lighting.BackgroundColor = 0x14161cff
	lighting.Ambient = 0xffffffff
	sound_service.Volume = 1
	root.Workspace = workspace
	root.StarterGui = starter_gui
	root.ReplicatedStorage = replicated_storage
	root.ReplicatedFirst = replicated_first
	root.ServerStorage = server_storage
	root.StarterPack = starter_pack
	root.StarterPlayer = starter_player
	root.Players = players
	root.Teams = teams
	root.Lighting = lighting
	root.SoundService = sound_service
	return setmetatable({
		root = root, game = root, Workspace = workspace, StarterGui = starter_gui,
		ReplicatedStorage = replicated_storage, ReplicatedFirst = replicated_first,
		ServerStorage = server_storage, StarterPack = starter_pack, StarterPlayer = starter_player,
		Players = players, Teams = teams, Lighting = lighting, SoundService = sound_service,
	}, Studio)
end

function Studio:GetService(name)
	local service = self.root:FindFirstChild(name)
	assert(service ~= nil, `unknown service '{tostring(name)}'`)
	return service
end

function Studio:create(class_name, properties, parent)
	local object = Instance.new(class_name, properties)
	if parent then object.Parent = parent end
	return object
end

function Studio:update(dt)
	Renderer.update(self.root, dt)
end

function Studio:draw_world()
	Renderer.draw_world(self.root)
end

function Studio:set_viewport_size(width, height)
	Renderer.set_viewport_size(width, height)
end

function Studio:draw_gui()
	Renderer.draw_gui(self.root)
end

function Studio:draw()
	Renderer.draw(self.root)
end

function Studio:clear()
	self.Workspace:ClearAllChildren()
	self.StarterGui:ClearAllChildren()
	self.ReplicatedStorage:ClearAllChildren()
	self.ReplicatedFirst:ClearAllChildren()
	self.ServerStorage:ClearAllChildren()
	self.StarterPack:ClearAllChildren()
	self.StarterPlayer:ClearAllChildren()
	self.Players:ClearAllChildren()
	self.Teams:ClearAllChildren()
	self.SoundService:ClearAllChildren()
end

function Studio:destroy()
	self.root:Destroy()
end

return Studio
