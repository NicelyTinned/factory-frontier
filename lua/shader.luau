-- First-class wrapper for the engine's native WGSL fragment shaders.
local Shader = {}
Shader.__index = Shader

local function vector(value)
	if type(value) ~= "table" then return 0, 0, 0, 0 end
	return value.x or value.X or value[1] or 0,
		value.y or value.Y or value[2] or 0,
		value.z or value.Z or value[3] or 0,
		value.w or value.W or value[4] or 0
end

function Shader.new(source)
	assert(type(source) == "string" and source ~= "", "Shader.new expects WGSL source")
	return setmetatable({ id = gfx.shader(source), source = source, values = {}, name = "CustomShader", _effect = nil }, Shader)
end

function Shader:set(slot, x, y, z, w)
	assert(type(slot) == "number" and slot % 1 == 0 and slot >= 0 and slot <= 3, "shader uniform slot must be 0..3")
	self.values[slot] = { x or 0, y or 0, z or 0, w or 0 }
	return self
end

function Shader:set_vector(slot, value)
	local x, y, z, w = vector(value)
	return self:set(slot, x, y, z, w)
end

function Shader:bind(overrides)
	gfx.use_shader(self.id)
	local values = overrides or self.values
	local zero_based = overrides == nil or values[0] ~= nil
	for slot = 0, 3 do
		local value = if zero_based then values[slot] else values[slot + 1]
		if value == nil then value = self.values[slot] end
		if value == nil then value = {} end
		local x, y, z, w = vector(value)
		gfx.uniform(slot, x, y, z, w)
	end
	if self._effect then self._effect.apply(self.parameters or {}) end
end

function Shader:unbind()
	gfx.use_shader()
end

function Shader:use()
	self:bind()
	return self
end

function Shader:clear()
	table.clear(self.values)
	return self
end

function Shader.from_effect(name, parameters)
	local PostFX = require("@engine/postfx")
	local effect = PostFX.effects[name]
	assert(effect ~= nil, `unknown shader effect '{tostring(name)}'`)
	local shader = setmetatable({
		id = gfx.shader(effect.source), source = effect.source, values = {},
		name = name, _effect = effect, parameters = parameters or {},
	}, Shader)
	return shader
end

Shader.effects = { "grayscale", "invert", "sepia", "tint", "vignette", "scanlines", "pixelate", "wave" }
return Shader
