-- Roblox-inspired 2D dimension value. Scale is relative to the parent size;
-- Offset is measured in pixels.
local UDim2 = {}
local UDim2MT = {}
UDim2MT.__index = UDim2MT

export type UDim = {
	Scale: number,
	Offset: number,
}

export type UDim2 = {
	X: UDim,
	Y: UDim,
	clone: (self: UDim2) -> UDim2,
}

local function finite(value: number, label: string): number
	assert(type(value) == "number" and value == value and math.abs(value) < math.huge,
		`UDim2.{label} must be a finite number`)
	return value
end

function UDim2.new(x_scale: number?, x_offset: number?, y_scale: number?, y_offset: number?): UDim2
	return setmetatable({
		X = {
			Scale = finite(x_scale or 0, "xScale"),
			Offset = finite(x_offset or 0, "xOffset"),
		},
		Y = {
			Scale = finite(y_scale or 0, "yScale"),
			Offset = finite(y_offset or 0, "yOffset"),
		},
	}, UDim2MT) :: any
end

function UDim2.fromScale(x_scale: number, y_scale: number): UDim2
	return UDim2.new(x_scale, 0, y_scale, 0)
end

function UDim2.fromOffset(x_offset: number, y_offset: number): UDim2
	return UDim2.new(0, x_offset, 0, y_offset)
end

function UDim2.zero(): UDim2
	return UDim2.new(0, 0, 0, 0)
end

function UDim2.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == UDim2MT
end

function UDim2.clone(value: UDim2): UDim2
	return UDim2.new(value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset)
end

function UDim2MT:clone(): UDim2
	return UDim2.clone(self)
end

function UDim2MT:__tostring(): string
	return `UDim2({self.X.Scale}, {self.X.Offset}, {self.Y.Scale}, {self.Y.Offset})`
end

function UDim2MT:__eq(other: any): boolean
	return UDim2.is(other)
		and self.X.Scale == other.X.Scale and self.X.Offset == other.X.Offset
		and self.Y.Scale == other.Y.Scale and self.Y.Offset == other.Y.Offset
end

return UDim2
