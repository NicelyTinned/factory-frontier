--!strict
-- Reusable multi-touch controls. Call controls:update() in game.update()
-- and controls:draw() in game.draw(). They feed the same key API as hardware.

local Mobile = {}
local Controls = {}
Controls.__index = Controls

export type Button = {
	x: number, y: number, w: number, h: number,
	key: string, label: string, down: boolean, style: any,
}

export type Joystick = {
	x: number, y: number, radius: number, deadzone: number, threshold: number,
	pointer_id: number?, axis_x: number, axis_y: number,
	keys: { left: string?, right: string?, up: string?, down: string? },
	style: any,
}

export type Controls = typeof(setmetatable({} :: {
	buttons: { Button }, _joystick: Joystick?, _down: { [string]: boolean },
}, Controls))

local DEFAULT_STYLE = {
	button = 0x263247bb,
	button_down = 0x5576aaff,
	button_text = 0xffffffff,
	stick_base = 0x26324799,
	stick_knob = 0x8ca9d8cc,
}

local function point_in_rect(px: number, py: number, x: number, y: number, w: number, h: number): boolean
	return px >= x and py >= y and px <= x + w and py <= y + h
end

local function clamp_vector(x: number, y: number, radius: number): (number, number)
	local length = math.sqrt(x * x + y * y)
	if length > radius and length > 0 then
		return x / length * radius, y / length * radius
	end
	return x, y
end

function Mobile.new(): Controls
	return setmetatable({ buttons = {}, _joystick = nil, _down = {} }, Controls)
end

function Controls.button(self: Controls, x: number, y: number, w: number, h: number, key: string, label: string?, style: any?): Button
	assert(w > 0 and h > 0, "mobile button size must be positive")
	assert(key ~= "", "mobile button needs a key name")
	local b: Button = { x = x, y = y, w = w, h = h, key = key, label = label or "", down = false, style = style or {} }
	table.insert(self.buttons, b)
	return b
end

function Controls.joystick(self: Controls, x: number, y: number, radius: number, options: any?): Joystick
	assert(radius > 0, "mobile joystick radius must be positive")
	local opts = options or {}
	local keys = opts.keys or {}
	local j: Joystick = {
		x = x, y = y, radius = radius,
		deadzone = math.clamp(opts.deadzone or 0.18, 0, 0.9),
		threshold = math.clamp(opts.threshold or 0.35, 0.05, 1),
		pointer_id = nil,
		axis_x = 0, axis_y = 0,
		keys = {
			left = keys.left or "left",
			right = keys.right or "right",
			up = keys.up or "up",
			down = keys.down or "down",
		},
		style = opts.style or {},
	}
	self._joystick = j
	return j
end

function Controls.update(self: Controls)
	local next_down: { [string]: boolean } = {}

	-- Buttons are independent hit regions, so separate fingers can press
	-- different buttons (or a button and the joystick) at the same time.
	for _, b in self.buttons do
		local down = false
		for i = 1, input.pointer_count() do
			local px, py = input.pointer(i)
			if px ~= nil and point_in_rect(px, py, b.x, b.y, b.w, b.h) then
				down = true
				break
			end
		end
		b.down = down
		if down then next_down[b.key] = true end
	end

	local j = self._joystick
	if j then
		local px: number? = nil
		local py: number? = nil
		if j.pointer_id == nil then
			for i = 1, input.pressed_count() do
				local tx, ty, id = input.pressed(i)
				if tx ~= nil then
					local dx, dy = tx - j.x, ty - j.y
					if dx * dx + dy * dy <= j.radius * j.radius then
						j.pointer_id = id
						break
					end
				end
			end
		end

		if j.pointer_id ~= nil then
			for i = 1, input.pointer_count() do
				local tx, ty, id = input.pointer(i)
				if id == j.pointer_id then
					px, py = tx, ty
					break
				end
			end
		end

		if px == nil or py == nil then
			j.pointer_id = nil
			j.axis_x, j.axis_y = 0, 0
		else
			local dx, dy = clamp_vector(px - j.x, py - j.y, j.radius)
			local vx, vy = dx / j.radius, dy / j.radius
			local magnitude = math.sqrt(vx * vx + vy * vy)
			if magnitude <= j.deadzone then
				vx, vy = 0, 0
			else
				local scaled = (magnitude - j.deadzone) / (1 - j.deadzone)
				vx, vy = vx / magnitude * scaled, vy / magnitude * scaled
			end
			j.axis_x, j.axis_y = vx, vy
		end

		if j.axis_x <= -j.threshold and j.keys.left then next_down[j.keys.left] = true end
		if j.axis_x >= j.threshold and j.keys.right then next_down[j.keys.right] = true end
		if j.axis_y <= -j.threshold and j.keys.up then next_down[j.keys.up] = true end
		if j.axis_y >= j.threshold and j.keys.down then next_down[j.keys.down] = true end
	end

	-- Aggregate all controls before changing virtual key state. If two controls
	-- share a key, releasing one won't accidentally release the other.
	for key in self._down do
		if not next_down[key] then input.virtual_key(key, false) end
	end
	for key in next_down do
		if not self._down[key] then input.virtual_key(key, true) end
	end
	self._down = next_down
end

function Controls.draw(self: Controls)
	for _, b in self.buttons do
		local style = b.style
		local color = if b.down then (style.down or DEFAULT_STYLE.button_down) else (style.color or DEFAULT_STYLE.button)
		gfx.rrect(b.x, b.y, b.w, b.h, style.radius or 10, color)
		if b.label ~= "" then
			local size = style.size or 16
			local tw = gfx.measure(b.label, size)
			gfx.text(b.label, b.x + (b.w - tw) * 0.5, b.y + (b.h - size) * 0.5, size, style.text or DEFAULT_STYLE.button_text)
		end
	end

	local j = self._joystick
	if j then
		local style = j.style
		gfx.circle(j.x, j.y, j.radius, style.base or DEFAULT_STYLE.stick_base)
		gfx.circle(j.x + j.axis_x * j.radius * 0.68, j.y + j.axis_y * j.radius * 0.68,
			j.radius * 0.38, style.knob or DEFAULT_STYLE.stick_knob)
	end
end

function Controls.clear(self: Controls)
	for key in self._down do input.virtual_key(key, false) end
	self._down = {}
	for _, b in self.buttons do b.down = false end
	if self._joystick then
		self._joystick.pointer_id = nil
		self._joystick.axis_x, self._joystick.axis_y = 0, 0
	end
end

function Mobile.is_supported(): boolean
	return engine.platform == "android"
end

return Mobile
