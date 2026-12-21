-- Roblox-inspired 2D Instance tree. Properties live in _props so writes are
-- observable even after a property has been assigned for the first time.
local Signal = require("@engine/signal")
local Instance = {}
local InstanceMT = {}

local WHITE = 0xffffffff
local BASE_OBJECT = {
	Position = { x = 0, y = 0 }, Size = { x = 32, y = 32 }, AnchorPoint = { x = 0, y = 0 },
	Rotation = 0, Scale = { x = 1, y = 1 }, ZIndex = 0, Visible = true, Active = true, Color = WHITE,
	Transparency = 0, BlendMode = "alpha", Shader = nil, Uniforms = {},
}
local GUI_OBJECT = {
	Position = { x = 0, y = 0 }, Size = { x = 100, y = 40 }, AnchorPoint = { x = 0, y = 0 },
	Rotation = 0, Scale = { x = 1, y = 1 }, ZIndex = 0, LayoutOrder = 0, Visible = true, Active = true, BackgroundColor = 0x252a36ff,
	BackgroundTransparency = 0, ClipsDescendants = false, BlendMode = "alpha", Shader = nil, Uniforms = {},
}

local CLASSES = {
	Instance = { base = nil, defaults = { Name = "Instance", Archivable = true } },
	DataModel = { base = "Instance", defaults = { Name = "game" } },
	Folder = { base = "Instance", defaults = { Name = "Folder" } },
	Model = { base = "Folder", defaults = { Name = "Model", Position = { x = 0, y = 0 }, Rotation = 0, Scale = { x = 1, y = 1 } } },
	WorldModel = { base = "Model", defaults = { Name = "WorldModel" } },
	Configuration = { base = "Folder", defaults = { Name = "Configuration" } },
	Attachment = { base = "Instance", defaults = { Name = "Attachment", Position = { x = 0, y = 0 }, Rotation = 0 } },

	ValueBase = { base = "Instance", defaults = { Name = "Value", Value = nil } },
	BoolValue = { base = "ValueBase", defaults = { Name = "BoolValue", Value = false } },
	IntValue = { base = "ValueBase", defaults = { Name = "IntValue", Value = 0 } },
	NumberValue = { base = "ValueBase", defaults = { Name = "NumberValue", Value = 0 } },
	StringValue = { base = "ValueBase", defaults = { Name = "StringValue", Value = "" } },
	Vector2Value = { base = "ValueBase", defaults = { Name = "Vector2Value", Value = { x = 0, y = 0 } } },
	ColorValue = { base = "ValueBase", defaults = { Name = "ColorValue", Value = WHITE } },
	ObjectValue = { base = "ValueBase", defaults = { Name = "ObjectValue", Value = nil } },
	BindableEvent = { base = "Instance", defaults = { Name = "BindableEvent" } },
	BindableFunction = { base = "Instance", defaults = { Name = "BindableFunction", OnInvoke = nil } },

	Object = { base = "Instance", defaults = BASE_OBJECT },
	Quad = { base = "Object", defaults = { Name = "Quad", Shape = "rect", CornerRadius = 0, Thickness = 2 } },
	Part = { base = "Quad", defaults = { Name = "Part" } },
	Circle = { base = "Object", defaults = { Name = "Circle", Shape = "circle" } },
	Ring = { base = "Object", defaults = { Name = "Ring", Shape = "ring", Thickness = 2 } },
	Line2D = { base = "Object", defaults = { Name = "Line2D", Shape = "line", Thickness = 2 } },
	Polygon2D = { base = "Object", defaults = { Name = "Polygon2D", Points = {}, Closed = true, Thickness = 2 } },
	Path2D = { base = "Object", defaults = { Name = "Path2D", Points = {}, Closed = false, Thickness = 2 } },
	Sprite = { base = "Object", defaults = { Name = "Sprite", Texture = nil, Image = "", Filter = "linear", Frame = 0, Sheet = nil, FlipX = false, FlipY = false, UV = nil, Animation = nil } },
	Text = { base = "Object", defaults = { Name = "Text", Text = "", TextSize = 16, TextColor = WHITE, Font = 0, TextAlignment = "left" } },
	TilemapObject = { base = "Object", defaults = { Name = "TilemapObject", Tilemap = nil } },
	ParticleEmitter = { base = "Object", defaults = {
		Name = "ParticleEmitter", Enabled = true, Rate = 10, Lifetime = 1, LifetimeVariance = 0,
		Speed = 30, SpeedVariance = 0, SpreadAngle = 180, Gravity = 0, Drag = 0,
		ParticleSize = 4, ParticleSizeEnd = 0, ParticleColor = WHITE, ParticleColorEnd = 0x00000000,
		ParticleShape = "circle", MaxParticles = 1000,
	} },
	Sound = { base = "Instance", defaults = {
		Name = "Sound", SoundId = "", Volume = 1, PlaybackSpeed = 1, Looped = false,
		Bus = "sfx",
	} },

	GuiBase2d = { base = "Instance", defaults = { Name = "GuiBase2d" } },
	LayerCollector = { base = "GuiBase2d", defaults = { Name = "LayerCollector", Enabled = true, DisplayOrder = 0 } },
	ScreenGui = { base = "LayerCollector", defaults = { Name = "ScreenGui", Enabled = true, DisplayOrder = 0 } },
	GuiObject = { base = "GuiBase2d", defaults = GUI_OBJECT },
	Frame = { base = "GuiObject", defaults = { Name = "Frame", CornerRadius = 0 } },
	ScrollingFrame = { base = "Frame", defaults = {
		Name = "ScrollingFrame", ClipsDescendants = true, ScrollingEnabled = true,
		CanvasSize = { x = 0, y = 0 }, CanvasPosition = { x = 0, y = 0 },
		ScrollingDirection = "xy", ScrollBarThickness = 8, ScrollBarImageColor = 0x9aa3b5ff,
		ScrollBarImageTransparency = 0, AutomaticCanvasSize = "none",
	} },
	ViewportFrame = { base = "Frame", defaults = { Name = "ViewportFrame", ClipsDescendants = true } },
	CanvasGroup = { base = "Frame", defaults = { Name = "CanvasGroup", GroupTransparency = 0 } },
	TextLabel = { base = "GuiObject", defaults = {
		Name = "TextLabel", Text = "Label", TextSize = 16, TextColor = WHITE, Font = 0,
		TextXAlignment = "left", TextYAlignment = "center", TextWrapped = false,
		TextScaled = false, TextTransparency = 0,
		BackgroundTransparency = 1, Padding = 0,
	} },
	TextBox = { base = "TextLabel", defaults = {
		Name = "TextBox", Text = "", PlaceholderText = "", PlaceholderColor = 0x9aa3b5ff,
		ClearTextOnFocus = true, MultiLine = false, TextEditable = true, Focused = false,
		TextXAlignment = "left",
	} },
	TextButton = { base = "TextLabel", defaults = {
		Name = "TextButton", BackgroundColor = 0x34394aff, BackgroundTransparency = 0,
		AutoButtonColor = true, HoverColor = 0x4b5670ff, PressedColor = 0x657daaff,
		Selectable = true, Modal = false,
	} },
	ImageLabel = { base = "GuiObject", defaults = {
		Name = "ImageLabel", Image = "", Texture = nil, Filter = "linear", ImageColor = WHITE,
		ImageTransparency = 0, BackgroundTransparency = 1, ScaleMode = "stretch",
	} },
	ImageButton = { base = "ImageLabel", defaults = {
		Name = "ImageButton", AutoButtonColor = true, HoverColor = 0x4b5670ff,
		PressedColor = 0x657daaff, Selectable = true,
	} },

	UIComponent = { base = "Instance", defaults = { Name = "UIComponent" } },
	UILayout = { base = "UIComponent", defaults = { Name = "UILayout", SortOrder = "LayoutOrder" } },
	UIConstraint = { base = "UIComponent", defaults = { Name = "UIConstraint" } },
	UIListLayout = { base = "UILayout", defaults = {
		Name = "UIListLayout", FillDirection = "vertical", Padding = 0, SortOrder = "LayoutOrder",
		HorizontalAlignment = "left", VerticalAlignment = "top",
	} },
	UIGridLayout = { base = "UILayout", defaults = {
		Name = "UIGridLayout", CellSize = { x = 64, y = 64 }, CellPadding = { x = 4, y = 4 },
		FillDirection = "horizontal", FillDirectionMaxCells = 0, HorizontalAlignment = "left",
		VerticalAlignment = "top", SortOrder = "LayoutOrder",
	} },
	UITableLayout = { base = "UILayout", defaults = {
		Name = "UITableLayout", FillDirection = "horizontal",
		CellPadding = { x = 0, y = 0 }, CellSize = { x = 100, y = 32 },
	} },
	UIPageLayout = { base = "UILayout", defaults = {
		Name = "UIPageLayout", CurrentPage = nil, CurrentPageIndex = 1, FillDirection = "horizontal",
		Circular = false, Padding = 0,
	} },
	UIPadding = { base = "UIComponent", defaults = { Name = "UIPadding", Left = 0, Right = 0, Top = 0, Bottom = 0 } },
	UICorner = { base = "UIComponent", defaults = { Name = "UICorner", CornerRadius = 8 } },
	UIStroke = { base = "UIComponent", defaults = { Name = "UIStroke", Color = WHITE, Thickness = 1, Transparency = 0 } },
	UIGradient = { base = "UIComponent", defaults = {
		Name = "UIGradient", Color0 = WHITE, Color1 = WHITE, Transparency0 = 0, Transparency1 = 0,
		Rotation = 0, Offset = { x = 0, y = 0 }, Enabled = true,
	} },
	UIScale = { base = "UIComponent", defaults = { Name = "UIScale", Scale = 1 } },
	UIAspectRatioConstraint = { base = "UIConstraint", defaults = { Name = "UIAspectRatioConstraint", AspectRatio = 1, DominantAxis = "width" } },
	UISizeConstraint = { base = "UIConstraint", defaults = { Name = "UISizeConstraint", MinSize = { x = 0, y = 0 }, MaxSize = { x = 100000, y = 100000 } } },
	UITextSizeConstraint = { base = "UIConstraint", defaults = { Name = "UITextSizeConstraint", MinTextSize = 1, MaxTextSize = 100 } },
}

local next_id = 0

local function copy_value(value)
	if type(value) ~= "table" then return value end
	if getmetatable(value) ~= nil then
		if type(value.clone) == "function" then return value:clone() end
		return value
	end
	local copy = {}
	for k, v in value do copy[k] = copy_value(v) end
	return copy
end

local function class_is_a(class_name, wanted)
	local current = class_name
	while current do
		if current == wanted then return true end
		local definition = CLASSES[current]
		current = if definition then definition.base else nil
	end
	return false
end

local function fire_property(self, key, value, previous)
	local signals = rawget(self, "_signals")
	if signals then
		if key == "Value" and class_is_a(rawget(self, "_class"), "ValueBase") then
			signals.Changed:Fire(value)
		else
			signals.Changed:Fire(key, value)
		end
		local signal = signals.properties[key]
		if signal then signal:Fire(value, previous) end
	end
end

local function unlink_child(parent, child)
	local children = rawget(parent, "_children")
	for i = #children, 1, -1 do
		if children[i] == child then table.remove(children, i); break end
	end
	local signals = rawget(parent, "_signals")
	if signals then signals.ChildRemoved:Fire(child) end
end

local function fire_descendants(ancestor, event_name, instance)
	local cursor = ancestor
	while cursor do
		local signal = cursor._signals and cursor._signals[event_name]
		if signal then signal:Fire(instance) end
		cursor = cursor.Parent
	end
end

local function set_parent(self, parent)
	assert(parent == nil or Instance.is_instance(parent), "Parent must be an Instance or nil")
	assert(not rawget(self, "_destroyed"), "cannot parent a destroyed Instance")
	assert(parent == nil or not rawget(parent, "_destroyed"), "cannot parent to a destroyed Instance")
	if parent == self then error("an Instance cannot be its own parent", 3) end
	local cursor = parent
	while cursor do
		assert(cursor ~= self, "parenting would create an Instance cycle")
		cursor = cursor.Parent
	end
	local old = rawget(self, "_parent")
	if old == parent then return end
	local descendants = self:GetDescendants()
	if old then
		fire_descendants(old, "DescendantRemoving", self)
		for _, descendant in descendants do fire_descendants(old, "DescendantRemoving", descendant) end
		unlink_child(old, self)
	end
	rawset(self, "_parent", parent)
	if parent then
		local children = rawget(parent, "_children")
		children[#children + 1] = self
		parent._signals.ChildAdded:Fire(self)
		fire_descendants(parent, "DescendantAdded", self)
		for _, descendant in descendants do fire_descendants(parent, "DescendantAdded", descendant) end
	end
	fire_property(self, "Parent", parent, old)
	self._signals.AncestryChanged:Fire(self, parent)
end

InstanceMT.__index = function(self, key)
	local method = Instance[key]
	if method ~= nil then return method end
	if key == "Parent" then return rawget(self, "_parent") end
	if key == "ClassName" then return rawget(self, "_class") end
	if key == "Children" then return Instance.GetChildren(self) end
	if key == "Playing" and rawget(self, "_class") == "Sound" then return Instance.IsPlaying(self) end
	local signals = rawget(self, "_signals")
	if signals and signals[key] then return signals[key] end
	local props = rawget(self, "_props")
	if props and props[key] ~= nil then return props[key] end
	if type(key) == "string" then
		for _, child in rawget(self, "_children") do
			if child.Name == key then return child end
		end
	end
	return nil
end

InstanceMT.__tostring = function(self)
	return Instance.GetFullName(self)
end

InstanceMT.__newindex = function(self, key, value)
	if key == "Parent" then set_parent(self, value); return end
	if key == "ClassName" or key == "Children" then error(key .. " is read-only", 2) end
	if string.sub(tostring(key), 1, 1) == "_" then rawset(self, key, value); return end
	if key == "Playing" and rawget(self, "_class") == "Sound" then
		if value then Instance.Play(self) else Instance.Stop(self) end
		return
	end
	if key == "Value" then
		local class_name = rawget(self, "_class")
		if class_name == "BoolValue" then assert(type(value) == "boolean", "BoolValue.Value must be boolean")
		elseif class_name == "IntValue" then assert(type(value) == "number" and value % 1 == 0, "IntValue.Value must be an integer")
		elseif class_name == "NumberValue" then assert(type(value) == "number" and value == value and math.abs(value) < math.huge, "NumberValue.Value must be finite")
		elseif class_name == "StringValue" then assert(type(value) == "string", "StringValue.Value must be a string")
		elseif class_name == "Vector2Value" then
			assert(type(value) == "table" and type(value.x or value.X or value[1]) == "number" and type(value.y or value.Y or value[2]) == "number", "Vector2Value.Value must contain numeric x and y")
		elseif class_name == "ColorValue" then assert(type(value) == "number", "ColorValue.Value must be a packed color number")
		elseif class_name == "ObjectValue" then assert(value == nil or Instance.is_instance(value), "ObjectValue.Value must be an Instance or nil") end
	end
	local props = rawget(self, "_props")
	if not props then rawset(self, key, value); return end
	local previous = props[key]
	props[key] = value
	if previous ~= value then fire_property(self, key, value, previous) end
	if previous ~= value and rawget(self, "_class") == "Sound" then
		if key == "SoundId" then
			local was_playing = self:IsPlaying()
			if self._voice then self._voice:stop(); self._voice = nil end
			self._paused = false
			self._sound = nil
			if was_playing then fire_property(self, "Playing", false, true) end
		elseif self._voice and (key == "Volume" or key == "PlaybackSpeed" or key == "Looped") then
			self._voice:set({
				volume = self.Volume or 1, pitch = self.PlaybackSpeed or 1,
				loop = self.Looped == true,
			})
		end
	elseif previous ~= value and key == "MaxParticles" and self:IsA("ParticleEmitter") and self._emitter then
		self._emitter.max_particles = math.max(1, math.floor(value or 1))
	end
end

function Instance.new(class_name, properties)
	assert(type(class_name) == "string" and CLASSES[class_name] ~= nil, `Instance.new: unknown class '{tostring(class_name)}'`)
	next_id += 1
	local props = { Name = class_name, Archivable = true }
	local constructor_children = if properties then properties.Children else nil
	local chain = {}
	local cursor = class_name
	while cursor do
		local definition = CLASSES[cursor]
		chain[#chain + 1] = definition
		cursor = definition.base
	end
	for i = #chain, 1, -1 do
		for key, value in chain[i].defaults do props[key] = copy_value(value) end
	end
	props.Name = CLASSES[class_name].defaults.Name or class_name
	local self = setmetatable({
		_id = next_id, _class = class_name, _props = props, _children = {}, _parent = nil,
		_destroyed = false, _signals = {
			Changed = Signal.new(), ChildAdded = Signal.new(), ChildRemoved = Signal.new(),
			DescendantAdded = Signal.new(), DescendantRemoving = Signal.new(),
			AncestryChanged = Signal.new(), Destroying = Signal.new(), Activated = Signal.new(),
			InputBegan = Signal.new(), InputChanged = Signal.new(), InputEnded = Signal.new(),
			MouseEnter = Signal.new(), MouseLeave = Signal.new(), MouseButton1Down = Signal.new(),
			MouseButton1Up = Signal.new(), MouseButton1Click = Signal.new(), FocusGained = Signal.new(), FocusLost = Signal.new(),
			Event = Signal.new(), properties = {},
		}, _attributes = {}, _hovered = false,
	}, InstanceMT)
	if class_is_a(class_name, "ParticleEmitter") then
		local Particles = require("@engine/particles")
		self._emitter = Particles.new({}, self.MaxParticles)
		self._emit_accumulator = 0
	end
	if properties then
		for key, value in properties do
			if key ~= "Parent" and key ~= "Children" then self[key] = value end
		end
		if properties.Parent then self.Parent = properties.Parent end
	end
	if constructor_children ~= nil then
		assert(type(constructor_children) == "table", "Instance.new: Children must be a table")
		for key, child in constructor_children do
			assert(Instance.is_instance(child), "Instance.new: every Children entry must be an Instance")
			if type(key) == "string" and child.Name == child.ClassName then
				child.Name = key
			end
			child.Parent = self
		end
	end
	if self:IsA("ParticleEmitter") and self._emitter then
		self._emitter.max_particles = math.max(1, self.MaxParticles or 1000)
	end
	return self
end

function Instance.is_instance(value)
	return type(value) == "table" and getmetatable(value) == InstanceMT
end

function Instance.is_class(class_name)
	return CLASSES[class_name] ~= nil
end

function Instance.classes()
	local out = {}
	for name in CLASSES do out[#out + 1] = name end
	table.sort(out)
	return out
end

function Instance:IsA(class_name)
	return class_is_a(self._class, class_name)
end

function Instance:GetChildren()
	return table.clone(self._children)
end

function Instance:GetDescendants()
	local result = {}
	local function visit(parent)
		for _, child in parent._children do
			result[#result + 1] = child
			visit(child)
		end
	end
	visit(self)
	return result
end

function Instance:FindFirstChild(name, recursive)
	assert(type(name) == "string", "FindFirstChild expects a string name")
	for _, child in self._children do
		if child.Name == name then return child end
	end
	if recursive then
		for _, child in self._children do
			local found = child:FindFirstChild(name, true)
			if found then return found end
		end
	end
	return nil
end

function Instance:FindFirstChildOfClass(class_name)
	for _, child in self._children do
		if child:IsA(class_name) then return child end
	end
	return nil
end

function Instance:FindFirstChildWhichIsA(class_name, recursive)
	for _, child in self._children do
		if child:IsA(class_name) then return child end
	end
	if recursive then
		for _, child in self._children do
			local found = child:FindFirstChildWhichIsA(class_name, true)
			if found then return found end
		end
	end
	return nil
end

function Instance:IsDescendantOf(ancestor)
	local parent = self.Parent
	while parent do
		if parent == ancestor then return true end
		parent = parent.Parent
	end
	return false
end

function Instance:GetService(name)
	assert(self:IsA("DataModel"), "GetService is only available on DataModel instances")
	local service = self:FindFirstChild(name)
	assert(service ~= nil, `unknown service '{tostring(name)}'`)
	return service
end

function Instance:FindFirstAncestor(name)
	local parent = self.Parent
	while parent do
		if parent.Name == name then return parent end
		parent = parent.Parent
	end
	return nil
end

function Instance:FindFirstAncestorOfClass(class_name)
	local parent = self.Parent
	while parent do
		if parent.ClassName == class_name then return parent end
		parent = parent.Parent
	end
	return nil
end

function Instance:FindFirstAncestorWhichIsA(class_name)
	local parent = self.Parent
	while parent do
		if parent:IsA(class_name) then return parent end
		parent = parent.Parent
	end
	return nil
end

function Instance:WaitForChild(name)
	assert(type(name) == "string", "WaitForChild expects a string name")
	-- The engine does not yield between script callbacks; this is an immediate lookup.
	return self:FindFirstChild(name)
end

function Instance:AddChild(child)
	assert(Instance.is_instance(child), "AddChild expects an Instance")
	child.Parent = self
	return child
end

function Instance:Remove()
	self.Parent = nil
	return self
end

function Instance:ClearAllChildren()
	for _, child in self:GetChildren() do child:Destroy() end
end

function Instance:Destroy()
	if self._destroyed then return end
	self._signals.Destroying:Fire()
	if self:IsA("Sound") and self._voice then self._voice:stop() end
	if self:IsA("ParticleEmitter") and self._emitter then self._emitter:clear() end
	for _, child in self:GetChildren() do child:Destroy() end
	self.Parent = nil
	self._destroyed = true
	for _, signal in self._signals do
		if type(signal) == "table" and signal.DisconnectAll then signal:DisconnectAll() end
	end
end

function Instance:Clone()
	assert(self.Archivable ~= false, `cannot clone non-archivable Instance '{self.Name}'`)
	local clone = Instance.new(self._class)
	for key, value in self._props do clone[key] = copy_value(value) end
	clone._attributes = copy_value(self._attributes)
	for _, child in self._children do
		if child.Archivable ~= false then child:Clone().Parent = clone end
	end
	return clone
end

function Instance:GetFullName()
	local names = { self.Name }
	local parent = self.Parent
	while parent do
		table.insert(names, 1, parent.Name)
		parent = parent.Parent
	end
	return table.concat(names, ".")
end

function Instance:SetAttribute(name, value)
	assert(type(name) == "string" and name ~= "", "attribute name must be a non-empty string")
	local previous = self._attributes[name]
	self._attributes[name] = value
	if previous ~= value then
		local signal = self._signals.properties["Attribute:" .. name]
		if signal then signal:Fire(value, previous) end
	end
end

function Instance:GetAttribute(name)
	return self._attributes[name]
end

function Instance:GetAttributes()
	return copy_value(self._attributes)
end

function Instance:GetPropertyChangedSignal(name)
	local signals = self._signals.properties
	if not signals[name] then signals[name] = Signal.new() end
	return signals[name]
end

function Instance:GetAttributeChangedSignal(name)
	return self:GetPropertyChangedSignal("Attribute:" .. name)
end

function Instance:GetProperty(name)
	return self[name]
end

function Instance:SetProperty(name, value)
	self[name] = value
end

function Instance:Connect(event_name, callback)
	local signal = self[event_name]
	assert(type(signal) == "table" and type(signal.Connect) == "function", `unknown event '{tostring(event_name)}'`)
	return signal:Connect(callback)
end

function Instance:__tostring()
	return self:GetFullName()
end

function Instance:IsAncestorOf(descendant)
	return Instance.is_instance(descendant) and descendant:IsDescendantOf(self)
end

function Instance:GetDebugId()
	return string.format("Instance-%08d", self._id)
end

local function page_children(parent)
	local pages = {}
	for _, child in parent:GetChildren() do
		if child:IsA("GuiObject") then pages[#pages + 1] = child end
	end
	table.sort(pages, function(a, b)
		local za, zb = a.ZIndex or 0, b.ZIndex or 0
		if za ~= zb then return za < zb end
		local la, lb = a.LayoutOrder or 0, b.LayoutOrder or 0
		if la ~= lb then return la < lb end
		return a._id < b._id
	end)
	return pages
end

function Instance:Next()
	assert(self:IsA("UIPageLayout"), "Next is only available on UIPageLayout")
	local parent = self.Parent
	if not parent then return nil end
	local pages = page_children(parent)
	if #pages == 0 then return nil end
	local index = self.CurrentPageIndex or 1
	index = if self.Circular then (index % #pages) + 1 else math.min(#pages, index + 1)
	self.CurrentPageIndex = index
	self.CurrentPage = pages[index]
	return self.CurrentPage
end

function Instance:Previous()
	assert(self:IsA("UIPageLayout"), "Previous is only available on UIPageLayout")
	local parent = self.Parent
	if not parent then return nil end
	local pages = page_children(parent)
	if #pages == 0 then return nil end
	local index = self.CurrentPageIndex or 1
	index = if self.Circular then ((index - 2) % #pages) + 1 else math.max(1, index - 1)
	self.CurrentPageIndex = index
	self.CurrentPage = pages[index]
	return self.CurrentPage
end

function Instance:JumpTo(page_object)
	assert(self:IsA("UIPageLayout"), "JumpTo is only available on UIPageLayout")
	assert(Instance.is_instance(page_object) and page_object:IsA("GuiObject"), "JumpTo expects a GuiObject page")
	local parent = self.Parent
	if not parent or page_object.Parent ~= parent then return false end
	for i, child in page_children(parent) do
		if child == page_object then
			self.CurrentPageIndex = i
			self.CurrentPage = child
			return true
		end
	end
	return false
end

function Instance:CaptureFocus()
	assert(self:IsA("TextBox"), "CaptureFocus is only available on TextBox")
	self._capture_focus = true
end

function Instance:ReleaseFocus(submitted)
	assert(self:IsA("TextBox"), "ReleaseFocus is only available on TextBox")
	self._release_focus = submitted == true
end

function Instance:Clear()
	assert(self:IsA("TextBox"), "Clear is only available on TextBox")
	self.Text = ""
end

function Instance:Activate()
	assert(self:IsA("TextButton") or self:IsA("ImageButton"), "Activate is only available on buttons")
	self.Activated:Fire(self)
	self.MouseButton1Click:Fire()
end

function Instance:Fire(...)
	assert(self:IsA("BindableEvent"), "Fire is only available on BindableEvent")
	self.Event:Fire(...)
end

function Instance:Invoke(...)
	assert(self:IsA("BindableFunction"), "Invoke is only available on BindableFunction")
	assert(type(self.OnInvoke) == "function", "BindableFunction.OnInvoke is not set")
	return self.OnInvoke(...)
end

function Instance:Emit(count, options)
	assert(self:IsA("ParticleEmitter"), "Emit is only available on ParticleEmitter")
	self._pending_emit = {
		count = math.max(0, math.floor(count or 1)),
		options = if options then copy_value(options) else {},
	}
end

function Instance:ClearParticles()
	assert(self:IsA("ParticleEmitter"), "ClearParticles is only available on ParticleEmitter")
	self._emitter:clear()
end

function Instance:Play()
	assert(self:IsA("Sound"), "Play is only available on Sound")
	local path = self.SoundId or ""
	if path == "" then return nil end
	local Audio = require("@engine/audio")
	if not self._sound or self._sound.path ~= path then self._sound = Audio.load(path) end
	local was_playing = self:IsPlaying()
	if self._voice then self._voice:stop() end
	self._voice = self._sound:play({
		volume = self.Volume or 1, pitch = self.PlaybackSpeed or 1,
		loop = self.Looped == true, bus = self.Bus or "sfx",
	})
	self._paused = false
	local playing = self:IsPlaying()
	if was_playing ~= playing then fire_property(self, "Playing", playing, was_playing) end
	return self._voice
end

function Instance:Stop()
	assert(self:IsA("Sound"), "Stop is only available on Sound")
	local was_playing = self:IsPlaying()
	if self._voice then self._voice:stop() end
	self._paused = false
	if was_playing then fire_property(self, "Playing", false, true) end
end

function Instance:Pause()
	assert(self:IsA("Sound"), "Pause is only available on Sound")
	local was_playing = self:IsPlaying()
	if self._voice then self._voice:pause() end
	self._paused = true
	if was_playing then fire_property(self, "Playing", false, true) end
end

function Instance:Resume()
	assert(self:IsA("Sound"), "Resume is only available on Sound")
	local was_playing = self:IsPlaying()
	if self._voice then self._voice:resume() end
	self._paused = false
	local playing = self:IsPlaying()
	if was_playing ~= playing then fire_property(self, "Playing", playing, was_playing) end
end

function Instance:IsPlaying()
	if self:IsA("Sound") then
		return self._voice ~= nil and self._voice:is_playing() and self._paused ~= true
	end
	return false
end

Instance.Classes = CLASSES
return Instance
