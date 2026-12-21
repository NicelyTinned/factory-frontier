-- Hierarchical 2D renderer for Instance trees. Uses the native batched gfx API.
local Color = require("@engine/color")
local UDim2 = require("@engine/udim2")
local Renderer = {}
local WHITE = Color.WHITE

local images = {}
local focused_textbox = nil
local IDENTITY = { x = 0, y = 0, w = 0, h = 0, rotation = 0, sx = 1, sy = 1, alpha = 1 }
local viewport_width, viewport_height = 0, 0

local function pair(value, fallback_x, fallback_y, reference_width, reference_height)
	if UDim2.is(value) then
		return (reference_width or 0) * value.X.Scale + value.X.Offset,
			(reference_height or 0) * value.Y.Scale + value.Y.Offset
	end
	if type(value) == "number" then return value, value end
	if type(value) ~= "table" then return fallback_x, fallback_y end
	return value.x or value.X or value[1] or fallback_x, value.y or value.Y or value[2] or fallback_y
end

local function local_size(transform)
	local sx, sy = transform.sx or 1, transform.sy or 1
	return if sx ~= 0 then (transform.w or 0) / sx else 0,
		if sy ~= 0 then (transform.h or 0) / sy else 0
end

local function viewport_transform()
	return {
		x = 0, y = 0, w = viewport_width, h = viewport_height,
		rotation = 0, sx = 1, sy = 1, alpha = 1,
	}
end

local function find_modifier(node, class_name)
	for _, child in node._children do
		if child:IsA(class_name) and child.Enabled ~= false then return child end
	end
	return nil
end

local function clamp(value, minimum, maximum)
	return math.max(minimum, math.min(maximum, value))
end

local function transform_point(transform, x, y)
	local half_w, half_h = (transform.w or 0) * 0.5, (transform.h or 0) * 0.5
	local sx, sy = x * transform.sx - half_w, y * transform.sy - half_h
	local c, s = math.cos(transform.rotation), math.sin(transform.rotation)
	return transform.x + half_w + sx * c - sy * s, transform.y + half_h + sx * s + sy * c
end

local function node_transform(node, parent)
	if node:IsA("Model") or node:IsA("Attachment") then
		local px, py = pair(node.Position, 0, 0)
		local wx, wy = transform_point(parent, px, py)
		local sx, sy = pair(node.Scale, 1, 1)
		return {
			x = wx, y = wy, w = 0, h = 0,
			rotation = parent.rotation + math.rad(node.Rotation or 0),
			sx = parent.sx * sx, sy = parent.sy * sy,
			alpha = parent.alpha,
		}, nil
	end
	if not node:IsA("Object") and not node:IsA("GuiObject") then
		return parent, nil
	end
	local parent_width, parent_height = local_size(parent)
	local px, py = pair(node.Position, 0, 0, parent_width, parent_height)
	local sw, sh = pair(node.Size, 32, 32, parent_width, parent_height)
	local ax, ay = pair(node.AnchorPoint, 0, 0)
	local scale_x, scale_y = pair(node.Scale, 1, 1)

	local size_constraint = find_modifier(node, "UISizeConstraint")
	if size_constraint then
		local min_w, min_h = pair(size_constraint.MinSize, 0, 0)
		local max_w, max_h = pair(size_constraint.MaxSize, 100000, 100000)
		sw, sh = clamp(sw, min_w, max_w), clamp(sh, min_h, max_h)
	end
	local aspect = find_modifier(node, "UIAspectRatioConstraint")
	if aspect and (aspect.AspectRatio or 0) > 0 then
		local ratio = aspect.AspectRatio
		if aspect.DominantAxis == "height" then sw = sh * ratio else sh = sw / ratio end
	end
	local ui_scale = find_modifier(node, "UIScale")
	if ui_scale then
		local factor = math.max(0, ui_scale.Scale or 1)
		scale_x *= factor
		scale_y *= factor
	end

	local local_x = px - sw * ax
	local local_y = py - sh * ay
	local wx, wy = transform_point(parent, local_x, local_y)
	local sx, sy = parent.sx * scale_x, parent.sy * scale_y
	local alpha = parent.alpha * math.max(0, 1 - (node.Transparency or 0))
	if node:IsA("CanvasGroup") then alpha *= math.max(0, 1 - (node.GroupTransparency or 0)) end
	return {
		x = wx, y = wy,
		w = sw * sx, h = sh * sy,
		rotation = parent.rotation + math.rad(node.Rotation or 0),
		sx = sx, sy = sy,
		alpha = alpha,
	}, { w = sw * sx, h = sh * sy }
end

local function children_transform(node, transform)
	if not node:IsA("ScrollingFrame") then return transform end
	local scroll_x, scroll_y = pair(node.CanvasPosition, 0, 0)
	if scroll_x == 0 and scroll_y == 0 then return transform end
	local result = table.clone(transform)
	local c, sn = math.cos(transform.rotation), math.sin(transform.rotation)
	local dx, dy = scroll_x * transform.sx, scroll_y * transform.sy
	result.x -= c * dx - sn * dy
	result.y -= sn * dx + c * dy
	return result
end

local function alpha_color(color, opacity)
	local r, g, b, a = Color.unpack(color or Color.WHITE)
	return Color.rgba(r, g, b, a * math.max(0, math.min(1, opacity)))
end

local function world_rect(transform, size)
	local w, h = size.w, size.h
	local cx, cy = transform.x + w * 0.5, transform.y + h * 0.5
	local c, s = math.cos(transform.rotation), math.sin(transform.rotation)
	local function point(px, py)
		local dx, dy = px - w * 0.5, py - h * 0.5
		return cx + dx * c - dy * s, cy + dx * s + dy * c
	end
	local points = { { point(0, 0) }, { point(w, 0) }, { point(w, h) }, { point(0, h) } }
	local min_x, min_y, max_x, max_y = math.huge, math.huge, -math.huge, -math.huge
	for _, p in points do
		min_x, min_y = math.min(min_x, p[1]), math.min(min_y, p[2])
		max_x, max_y = math.max(max_x, p[1]), math.max(max_y, p[2])
	end
	return { x = min_x, y = min_y, w = max_x - min_x, h = max_y - min_y }
end

local function intersect(a, b)
	if not a then return b end
	if not b then return a end
	local x, y = math.max(a.x, b.x), math.max(a.y, b.y)
	local right, bottom = math.min(a.x + a.w, b.x + b.w), math.min(a.y + a.h, b.y + b.h)
	return { x = x, y = y, w = math.max(0, right - x), h = math.max(0, bottom - y) }
end

local function set_clip(clip)
	if clip then gfx.clip(clip.x, clip.y, clip.w, clip.h) else gfx.clip() end
end

local function apply_state(node)
	local blend = node.BlendMode or "alpha"
	if blend ~= "alpha" then gfx.blend(blend) end
	local shader = node.Shader
	if shader ~= nil then
		if type(shader) == "table" and type(shader.bind) == "function" then
			shader:bind(node.Uniforms)
		else
			gfx.use_shader(shader)
			local uniforms = node.Uniforms or {}
			local zero_based = uniforms[0] ~= nil
			for slot = 0, 3 do
				local v = if zero_based then uniforms[slot] else uniforms[slot + 1]
				v = v or {}
				local x, y = pair(v, 0, 0)
				local z, w = v.z or v.Z or v[3] or 0, v.w or v.W or v[4] or 0
				gfx.uniform(slot, x, y, z, w)
			end
		end
	end
end

local function clear_state(node)
	if node.Shader ~= nil then gfx.use_shader() end
	if node.BlendMode ~= nil and node.BlendMode ~= "alpha" then gfx.blend("alpha") end
end

local function draw_texture(node, x, y, w, h, rotation, tint, scale_mode)
	local texture = node.Texture
	local path = node.Image
	if type(texture) ~= "number" and type(path) == "string" and path ~= "" then
		local key = path .. "\0" .. (node.Filter or "linear")
		texture = images[key]
		if texture == nil then
			texture = gfx.image(path, node.Filter or "linear")
			images[key] = texture
		end
	end
	if type(texture) ~= "number" then return false end
	local uv = node.UV
	local u0, v0, u1, v1 = 0, 0, 1, 1
	if type(uv) == "table" then
		u0, v0 = uv.u0 or uv[1] or 0, uv.v0 or uv[2] or 0
		u1, v1 = uv.u1 or uv[3] or 1, uv.v1 or uv[4] or 1
	end
	if scale_mode == "contain" or scale_mode == "cover" then
		local tw, th = gfx.texture_size(texture)
		if tw > 0 and th > 0 and w > 0 and h > 0 then
			local image_ratio, box_ratio = tw / th, w / h
			if scale_mode == "contain" then
				local fit = math.min(w / tw, h / th)
				local dw, dh = tw * fit, th * fit
				x += (w - dw) * 0.5
				y += (h - dh) * 0.5
				w, h = dw, dh
			elseif image_ratio > box_ratio then
				local visible = box_ratio / image_ratio
				local crop = (1 - visible) * 0.5
				local span = u1 - u0
				u0 += span * crop
				u1 -= span * crop
			else
				local visible = image_ratio / box_ratio
				local crop = (1 - visible) * 0.5
				local span = v1 - v0
				v0 += span * crop
				v1 -= span * crop
			end
		end
	end
	if node.FlipX then u0, u1 = u1, u0 end
	if node.FlipY then v0, v1 = v1, v0 end
	gfx.sprite(texture, x, y, w, h, tint, rotation, u0, v0, u1, v1)
	return true
end

local function draw_outline(x, y, w, h, color, thickness, rotation)
	local c, s = math.cos(rotation), math.sin(rotation)
	local cx, cy = x + w * 0.5, y + h * 0.5
	local function point(px, py)
		local dx, dy = px - w * 0.5, py - h * 0.5
		return cx + dx * c - dy * s, cy + dx * s + dy * c
	end
	local x1, y1 = point(0, 0)
	local x2, y2 = point(w, 0)
	local x3, y3 = point(w, h)
	local x4, y4 = point(0, h)
	gfx.line(x1, y1, x2, y2, thickness, color)
	gfx.line(x2, y2, x3, y3, thickness, color)
	gfx.line(x3, y3, x4, y4, thickness, color)
	gfx.line(x4, y4, x1, y1, thickness, color)
end

local function child_modifier(node, class_name)
	return find_modifier(node, class_name)
end

local function corner_radius(node)
	local radius = node.CornerRadius or 0
	if radius <= 0 then
		local corner = child_modifier(node, "UICorner")
		if corner then radius = corner.CornerRadius or 0 end
	end
	return radius
end

local function multiply_color(base, tint)
	local br, bg, bb, ba = Color.unpack(base)
	local tr, tg, tb, ta = Color.unpack(tint)
	return Color.rgba(br * tr / 255, bg * tg / 255, bb * tb / 255, ba * ta / 255)
end

local function draw_gui_background(node, x, y, w, h, rotation, color, opacity, radius)
	local gradient = child_modifier(node, "UIGradient")
	if not gradient or rotation ~= 0 then
		if radius and radius > 0 and rotation == 0 then gfx.rrect(x, y, w, h, radius, alpha_color(color, opacity))
		else gfx.rect(x, y, w, h, alpha_color(color, opacity), rotation) end
		return
	end
	local vertical = math.abs((gradient.Rotation or 0) % 180) > 45 and math.abs((gradient.Rotation or 0) % 180) < 135
	local segments = 24
	local offset = gradient.Offset or { x = 0, y = 0 }
	local ox, oy = pair(offset, 0, 0)
	for i = 0, segments - 1 do
		local t = (i + 0.5) / segments
		local shifted = clamp(t + (if vertical then oy else ox), 0, 1)
		local tint = Color.lerp(gradient.Color0 or WHITE, gradient.Color1 or WHITE, shifted)
		local color_at = multiply_color(color, tint)
		local transparency = (gradient.Transparency0 or 0) + ((gradient.Transparency1 or 0) - (gradient.Transparency0 or 0)) * t
		local alpha = opacity * (1 - clamp(transparency, 0, 1))
		if vertical then
			local strip_h = h / segments
			gfx.rect(x, y + i * strip_h, w + 0.5, strip_h + 0.5, alpha_color(color_at, alpha))
		else
			local strip_w = w / segments
			gfx.rect(x + i * strip_w, y, strip_w + 0.5, h + 0.5, alpha_color(color_at, alpha))
		end
	end
end

local text_measure

local function effective_text_size(node, text, width, height)
	local size = node.TextSize or 16
	local constraint = child_modifier(node, "UITextSizeConstraint")
	local minimum = if constraint then constraint.MinTextSize or 1 else 1
	local maximum = if constraint then constraint.MaxTextSize or 100 else 100000
	if node.TextScaled and text ~= "" then
		local measured_w, measured_h = text_measure(text, size, node.Font)
		if measured_w > 0 and measured_h > 0 then
			size *= math.min(1, width / measured_w, height / measured_h)
		end
	end
	return clamp(size, minimum, maximum)
end

text_measure = function(text, size, font)
	if font and font ~= 0 then return gfx.measure_font(font, text, size) end
	return gfx.measure(text, size)
end

local function draw_text(text, x, y, w, h, size, color, font, alignment, vertical, wrapped)
	if wrapped and w > 0 then
		local lines, line = {}, ""
		for word in string.gmatch(text, "[^%s]+") do
			local candidate = if line == "" then word else line .. " " .. word
			local width = text_measure(candidate, size, font)
			if width > w and line ~= "" then
				lines[#lines + 1] = line
				line = word
			else
				line = candidate
			end
		end
		if line ~= "" then lines[#lines + 1] = line end
		text = table.concat(lines, "\n")
	end
	local text_w, text_h = text_measure(text, size, font)
	local draw_x = x
	if alignment == "center" then draw_x += (w - text_w) * 0.5
	elseif alignment == "right" then draw_x += w - text_w end
	local draw_y = y
	if vertical == "center" then draw_y += (h - text_h) * 0.5
	elseif vertical == "bottom" then draw_y += h - text_h end
	if font and font ~= 0 then gfx.text_font(font, text, draw_x, draw_y, size, color)
	else gfx.text(text, draw_x, draw_y, size, color) end
end

local function draw_node(node, transform, size, is_gui)
	if not size or not (node:IsA("Object") or node:IsA("GuiObject")) then return end
	if node:IsA("GuiObject") and not is_gui then return end
	local x, y, w, h = transform.x, transform.y, size.w, size.h
	local rotation = transform.rotation
	local opacity = transform.alpha
	if opacity <= 0 then return end
	apply_state(node)
	if node:IsA("ParticleEmitter") then
		if node._emitter then node._emitter:draw(opacity) end
	elseif node:IsA("TilemapObject") then
		local map = node.Tilemap
		if map and type(map.draw) == "function" then
			map:draw(x, y, alpha_color(node.Color or WHITE, opacity), transform.sx, transform.sy)
		end
	elseif node:IsA("Polygon2D") or node:IsA("Path2D") then
		local points = node.Points or {}
		if #points >= 2 then
			local c, sn = math.cos(rotation), math.sin(rotation)
			local function point(value)
				local px, py = pair(value, 0, 0)
				local dx, dy = px * transform.sx, py * transform.sy
				return x + dx * c - dy * sn, y + dx * sn + dy * c
			end
			for i = 1, #points - 1 do
				local x1, y1 = point(points[i])
				local x2, y2 = point(points[i + 1])
				gfx.line(x1, y1, x2, y2, node.Thickness or 2, alpha_color(node.Color or WHITE, opacity))
			end
			if node.Closed then
				local x1, y1 = point(points[#points])
				local x2, y2 = point(points[1])
				gfx.line(x1, y1, x2, y2, node.Thickness or 2, alpha_color(node.Color or WHITE, opacity))
			end
		end
	elseif node:IsA("Sprite") then
		if node.Sheet then
			local sheet = node.Sheet
			sheet:draw(node.Frame or 0, x, y, w, h, alpha_color(node.Color or WHITE, opacity), rotation, node.FlipX, node.FlipY)
		else
			draw_texture(node, x, y, w, h, rotation, alpha_color(node.Color or WHITE, opacity))
		end
	elseif node:IsA("Text") then
		draw_text(node.Text or "", x, y, w, h, node.TextSize or 16, alpha_color(node.TextColor or WHITE, opacity), node.Font, node.TextAlignment, "top")
	elseif node:IsA("ImageLabel") then
		local bg_alpha = (1 - (node.BackgroundTransparency or 0)) * opacity
		if bg_alpha > 0 then
			local background = node.BackgroundColor or 0x00000000
			if node.AutoButtonColor then
				if node._pressed then background = node.PressedColor or 0x657daaff
				elseif node._hovered then background = node.HoverColor or 0x4b5670ff end
			end
			local corner = corner_radius(node)
			draw_gui_background(node, x, y, w, h, rotation, background, bg_alpha, corner)
		end
		local image_color = node.ImageColor or WHITE
		if node.AutoButtonColor then
			if node._pressed then image_color = node.PressedColor or 0x657daaff
			elseif node._hovered then image_color = node.HoverColor or 0x4b5670ff end
		end
		draw_texture({ Texture = node.Texture, Image = node.Image, Filter = node.Filter, UV = node.UV },
			x, y, w, h, rotation, alpha_color(image_color, opacity * (1 - (node.ImageTransparency or 0))), node.ScaleMode)
	elseif node:IsA("TextLabel") then
		local bg_alpha = (1 - (node.BackgroundTransparency or 0)) * opacity
		if bg_alpha > 0 then
			local background = node.BackgroundColor or 0x00000000
			if node.AutoButtonColor then
				if node._pressed then background = node.PressedColor or 0x657daaff
				elseif node._hovered then background = node.HoverColor or 0x4b5670ff end
			end
			local corner = corner_radius(node)
			draw_gui_background(node, x, y, w, h, rotation, background, bg_alpha, corner)
		end
		local pad = node.Padding or 0
		local shown_text = node._display_text or node.Text or ""
		if shown_text == "" and node:IsA("TextBox") then shown_text = node.PlaceholderText or "" end
		local shown_color = if (node.Text or "") == "" and node:IsA("TextBox") then node.PlaceholderColor or 0x9aa3b5ff else node.TextColor or WHITE
		local font_size = effective_text_size(node, shown_text, w - pad * 2, h - pad * 2)
		draw_text(shown_text, x + pad, y + pad, w - pad * 2, h - pad * 2, font_size,
			alpha_color(shown_color, opacity * (1 - (node.TextTransparency or 0))), node.Font, node.TextXAlignment or "left", node.TextYAlignment or "center", node.TextWrapped)
	elseif node:IsA("GuiObject") then
		local bg_alpha = (1 - (node.BackgroundTransparency or 0)) * opacity
		if bg_alpha > 0 then
			local corner = corner_radius(node)
			draw_gui_background(node, x, y, w, h, rotation, node.BackgroundColor or 0x252a36ff, bg_alpha, corner)
		end
	elseif node:IsA("Quad") or node:IsA("Object") then
		local color = alpha_color(node.Color or WHITE, opacity)
		local shape = node.Shape or "rect"
		if shape == "circle" then gfx.circle(x + w * 0.5, y + h * 0.5, math.min(w, h) * 0.5, color)
		elseif shape == "ring" then gfx.ring(x + w * 0.5, y + h * 0.5, math.min(w, h) * 0.5, node.Thickness or 2, color)
		elseif shape == "line" then
			local c, sn = math.cos(rotation), math.sin(rotation)
			local cx, cy = x + w * 0.5, y + h * 0.5
			local function point(px, py)
				local dx, dy = px - w * 0.5, py - h * 0.5
				return cx + dx * c - dy * sn, cy + dx * sn + dy * c
			end
			local x1, y1 = point(0, 0)
			local x2, y2 = point(w, h)
			gfx.line(x1, y1, x2, y2, node.Thickness or 1, color)
		elseif shape == "rounded" and rotation == 0 then gfx.rrect(x, y, w, h, node.CornerRadius or 8, color)
		else gfx.rect(x, y, w, h, color, rotation) end
	end
	if is_gui and (node:IsA("GuiObject") or node:IsA("Object")) then
		local stroke = child_modifier(node, "UIStroke")
		if stroke and (stroke.Thickness or 0) > 0 then
			draw_outline(x, y, w, h, alpha_color(stroke.Color or WHITE, opacity * (1 - (stroke.Transparency or 0))), stroke.Thickness, rotation)
		end
	end
	clear_state(node)
end

local function draw_scrollbar(node, transform, size)
	if not node:IsA("ScrollingFrame") or (node.ScrollBarThickness or 0) <= 0 then return end
	local x, y, w, h = transform.x, transform.y, size.w, size.h
	local frame_w, frame_h = local_size(transform)
	local canvas_w, canvas_h = pair(node.CanvasSize, 0, 0, frame_w, frame_h)
	local scroll_x, scroll_y = pair(node.CanvasPosition, 0, 0)
	local thickness = node.ScrollBarThickness
	local color = alpha_color(node.ScrollBarImageColor or 0x9aa3b5ff,
		transform.alpha * (1 - (node.ScrollBarImageTransparency or 0)))
	if canvas_h > frame_h then
		local thumb_h = math.max(18, h * frame_h / canvas_h)
		local max_scroll = math.max(1, canvas_h - frame_h)
		local thumb_y = y + (h - thumb_h) * clamp(scroll_y / max_scroll, 0, 1)
		gfx.rrect(x + w - thickness, thumb_y, thickness, thumb_h, thickness * 0.5, color)
	end
	if canvas_w > frame_w then
		local thumb_w = math.max(18, w * frame_w / canvas_w)
		local max_scroll = math.max(1, canvas_w - frame_w)
		local thumb_x = x + (w - thumb_w) * clamp(scroll_x / max_scroll, 0, 1)
		gfx.rrect(thumb_x, y + h - thickness, thumb_w, thickness, thickness * 0.5, color)
	end
end

local function sorted_children(node)
	local children = node:GetChildren()
	table.sort(children, function(a, b)
		local za, zb = a.ZIndex or 0, b.ZIndex or 0
		if za ~= zb then return za < zb end
		local la, lb = a.LayoutOrder or 0, b.LayoutOrder or 0
		if la ~= lb then return la < lb end
		return a._id < b._id
	end)
	return children
end

local function set_pair_property(node, key, x, y)
	local current = node[key]
	local old_x, old_y = pair(current, nil, nil)
	if old_x ~= x or old_y ~= y then node[key] = { x = x, y = y } end
end

local function apply_list_layout(parent, parent_transform)
	local layout = child_modifier(parent, "UIListLayout")
	local grid = child_modifier(parent, "UIGridLayout")
	local table_layout = child_modifier(parent, "UITableLayout")
	local page = child_modifier(parent, "UIPageLayout")
	if not layout and not grid and not table_layout and not page then return end
	local parent_width, parent_height = local_size(parent_transform or IDENTITY)
	local inset = child_modifier(parent, "UIPadding")
	local left = if inset then (inset.Left or 0) else 0
	local top = if inset then (inset.Top or 0) else 0
	local right = if inset then (inset.Right or 0) else 0
	local bottom = if inset then (inset.Bottom or 0) else 0
	local gui_children = {}
	for _, child in sorted_children(parent) do
		if child:IsA("GuiObject") then gui_children[#gui_children + 1] = child end
	end

	if page then
		local current = page.CurrentPage
		local current_index = page.CurrentPageIndex or 1
		if current then
			for i, child in gui_children do
				if child == current then current_index = i; break end
			end
		end
		local pw, ph = parent_width, parent_height
		local vertical = string.lower(page.FillDirection or "horizontal") == "vertical"
		for i, child in gui_children do
			local offset = i - current_index
			local x = if vertical then 0 else offset * pw
			local y = if vertical then offset * ph else 0
			if page.Padding then
				if x < 0 then x -= page.Padding elseif x > 0 then x += page.Padding end
				if y < 0 then y -= page.Padding elseif y > 0 then y += page.Padding end
			end
			set_pair_property(child, "Position", x, y)
		end
		if gui_children[current_index] and page.CurrentPage ~= gui_children[current_index] then
			page.CurrentPage = gui_children[current_index]
		end
	elseif grid then
		local cell_w, cell_h = pair(grid.CellSize, 64, 64, parent_width, parent_height)
		local gap_x, gap_y = pair(grid.CellPadding, 4, 4, parent_width, parent_height)
		local parent_w, parent_h = parent_width, parent_height
		local horizontal = string.lower(grid.FillDirection or "horizontal") == "horizontal"
		local max_cells = grid.FillDirectionMaxCells or 0
		if max_cells <= 0 then
			if horizontal then
				max_cells = math.max(1, math.floor((parent_w - left - right + gap_x) / math.max(1, cell_w + gap_x)))
			else
				max_cells = math.max(1, math.floor((parent_h - top - bottom + gap_y) / math.max(1, cell_h + gap_y)))
			end
		end
		local rows = if horizontal then math.ceil(#gui_children / max_cells) else math.min(#gui_children, max_cells)
		local columns = if horizontal then math.min(#gui_children, max_cells) else math.ceil(#gui_children / max_cells)
		local content_w = columns * cell_w + math.max(0, columns - 1) * gap_x
		local content_h = rows * cell_h + math.max(0, rows - 1) * gap_y
		local offset_x = if grid.HorizontalAlignment == "center" then math.max(0, (parent_w - left - right - content_w) * 0.5)
			elseif grid.HorizontalAlignment == "right" then math.max(0, parent_w - left - right - content_w) else 0
		local offset_y = if grid.VerticalAlignment == "center" then math.max(0, (parent_h - top - bottom - content_h) * 0.5)
			elseif grid.VerticalAlignment == "bottom" then math.max(0, parent_h - top - bottom - content_h) else 0
		for i, child in gui_children do
			local row = math.floor((i - 1) / max_cells)
			local column = (i - 1) % max_cells
			if not horizontal then row, column = (i - 1) % max_cells, math.floor((i - 1) / max_cells) end
			set_pair_property(child, "Position", left + offset_x + column * (cell_w + gap_x), top + offset_y + row * (cell_h + gap_y))
			set_pair_property(child, "Size", cell_w, cell_h)
		end
	elseif table_layout then
		local cell_w, cell_h = pair(table_layout.CellSize, 100, 32, parent_width, parent_height)
		local gap_x, gap_y = pair(table_layout.CellPadding, 0, 0, parent_width, parent_height)
		local horizontal = string.lower(table_layout.FillDirection or "horizontal") == "horizontal"
		for i, child in gui_children do
			local x = if horizontal then left + (i - 1) * (cell_w + gap_x) else left
			local y = if horizontal then top else top + (i - 1) * (cell_h + gap_y)
			set_pair_property(child, "Position", x, y)
			set_pair_property(child, "Size", cell_w, cell_h)
		end
	else
		local horizontal = string.lower(layout.FillDirection or "vertical") == "horizontal"
		local x, y = left, top
		local total_w, total_h = 0, 0
		for _, child in gui_children do
			local w, h = pair(child.Size, 100, 40, parent_width, parent_height)
			if horizontal then total_w += w else total_h += h end
		end
		local count = #gui_children
		if count > 1 then
			if horizontal then total_w += (count - 1) * (layout.Padding or 0)
			else total_h += (count - 1) * (layout.Padding or 0) end
		end
		local parent_w, parent_h = parent_width, parent_height
		if horizontal and layout.HorizontalAlignment == "center" then
			x += math.max(0, (parent_w - left - right - total_w) * 0.5)
		elseif horizontal and layout.HorizontalAlignment == "right" then
			x += math.max(0, parent_w - left - right - total_w)
		end
		if not horizontal and layout.VerticalAlignment == "center" then
			y += math.max(0, (parent_h - top - bottom - total_h) * 0.5)
		elseif not horizontal and layout.VerticalAlignment == "bottom" then
			y += math.max(0, parent_h - top - bottom - total_h)
		end
		for _, child in gui_children do
			local w, h = pair(child.Size, 100, 40, parent_width, parent_height)
			set_pair_property(child, "Position", x, y)
			if horizontal then x += w + (layout.Padding or 0) else y += h + (layout.Padding or 0) end
		end
	end
	local content_w, content_h = 0, 0
	for _, child in gui_children do
		local x, y = pair(child.Position, 0, 0, parent_width, parent_height)
		local w, h = pair(child.Size, 100, 40, parent_width, parent_height)
		content_w = math.max(content_w, x + w + right)
		content_h = math.max(content_h, y + h + bottom)
	end
	local active_layout = layout or grid or table_layout or page
	if active_layout then set_pair_property(active_layout, "AbsoluteContentSize", content_w, content_h) end
	if parent:IsA("ScrollingFrame") then
		for _, child in gui_children do
			local x, y = pair(child.Position, 0, 0, parent_width, parent_height)
			local w, h = pair(child.Size, 100, 40, parent_width, parent_height)
			content_w = math.max(content_w, x + w + right)
			content_h = math.max(content_h, y + h + bottom)
		end
		local mode = string.lower(parent.AutomaticCanvasSize or "none")
		local old_w, old_h = pair(parent.CanvasSize, 0, 0, parent_width, parent_height)
		if mode == "xy" or mode == "x" then old_w = content_w end
		if mode == "xy" or mode == "y" then old_h = content_h end
		set_pair_property(parent, "CanvasSize", old_w, old_h)
	end
end

local function traverse_update(node, dt, parent_transform, inherited_visible, is_gui, inherited_clip)
	if node._destroyed then return end
	local visible = inherited_visible and node.Visible ~= false and node.Enabled ~= false
	if not visible then return end

	local update = node.OnUpdate or node.Update
	if type(update) == "function" then update(node, dt) end
	if node._destroyed then return end
	visible = inherited_visible and node.Visible ~= false and node.Enabled ~= false
	if not visible then return end

	if node:IsA("Sprite") and node.Animation and type(node.Animation.update) == "function" then
		node.Animation:update(dt)
		node.Frame = node.Animation.frame
	end

	local transform, size = node_transform(node, parent_transform)
	if node:IsA("ParticleEmitter") and node._emitter then
		node._emitter:update(dt)
		local function emit_particles(count, overrides)
			local speed = node.Speed or 30
			local options = {
				min_speed = math.max(0, speed - (node.SpeedVariance or 0)), max_speed = speed + (node.SpeedVariance or 0),
				angle = node.Direction or -90, spread = node.SpreadAngle or 180,
				life = node.Lifetime or 1, life_variance = node.LifetimeVariance or 0,
				size = node.ParticleSize or 4, size_end = node.ParticleSizeEnd or 0,
				color = node.ParticleColor or WHITE, color_end = node.ParticleColorEnd or 0x00000000,
				gravity = node.Gravity or 0, drag = node.Drag or 0, shape = node.ParticleShape or "circle",
			}
			if overrides then for key, value in overrides do options[key] = value end end
			node._emitter:emit(transform.x + transform.w * 0.5, transform.y + transform.h * 0.5, count, options)
		end
		if node._pending_emit then
			emit_particles(node._pending_emit.count, node._pending_emit.options)
			node._pending_emit = nil
		end
		if node.Enabled ~= false and (node.Rate or 0) > 0 then
			node._emit_accumulator += dt * node.Rate
			local count = math.floor(node._emit_accumulator)
			if count > 0 then
				node._emit_accumulator -= count
				emit_particles(count, nil)
			end
		end
	end
	local clip = inherited_clip
	if is_gui and node:IsA("GuiObject") and node.ClipsDescendants and size then
		clip = intersect(clip, world_rect(transform, size))
	end

	if is_gui and node:IsA("GuiObject") and node.Active ~= false then
		local function contains(px, py)
			if not size or px == nil or py == nil then return false end
			if clip and (px < clip.x or py < clip.y or px > clip.x + clip.w or py > clip.y + clip.h) then
				return false
			end
			local dx = px - (transform.x + size.w * 0.5)
			local dy = py - (transform.y + size.h * 0.5)
			local c, sn = math.cos(transform.rotation), math.sin(transform.rotation)
			local local_x = dx * c + dy * sn + size.w * 0.5
			local local_y = -dx * sn + dy * c + size.h * 0.5
			return local_x >= 0 and local_y >= 0 and local_x <= size.w and local_y <= size.h
		end
		local hovered = false
		if size then
			-- The mouse position remains available while the mouse is not pressed;
			-- touch pointers are included separately for mobile hover/drag states.
			if engine.platform ~= "android" then
				local mx, my = input.mouse()
				hovered = contains(mx, my)
			end
			if not hovered then
				for i = 1, input.pointer_count() do
					local px, py = input.pointer(i)
					if contains(px, py) then hovered = true; break end
				end
			end
		end
		if hovered ~= node._hovered then
			node._hovered = hovered
			if hovered then node.MouseEnter:Fire(node) else node.MouseLeave:Fire(node) end
		end
		if hovered and engine.platform ~= "android" then
			local mx, my = input.mouse()
			node.InputChanged:Fire(mx, my)
		end
		if hovered and node:IsA("ScrollingFrame") and node.ScrollingEnabled then
			local wheel_x, wheel_y = input.wheel()
			if wheel_x ~= 0 or wheel_y ~= 0 then
				local scroll_x, scroll_y = pair(node.CanvasPosition, 0, 0)
				local frame_w, frame_h = local_size(transform)
				local canvas_w, canvas_h = pair(node.CanvasSize, 0, 0, frame_w, frame_h)
				local direction = string.lower(node.ScrollingDirection or "xy")
				if direction == "xy" or direction == "x" then scroll_x = clamp(scroll_x - wheel_x * 32, 0, math.max(0, canvas_w - frame_w)) end
				if direction == "xy" or direction == "y" then scroll_y = clamp(scroll_y - wheel_y * 32, 0, math.max(0, canvas_h - frame_h)) end
				node.CanvasPosition = { x = scroll_x, y = scroll_y }
			end
		end

		local pressed_inside = false
		node._pointer_down = node._pointer_down or {}
		for i = 1, input.pressed_count() do
			local px, py, pointer_id = input.pressed(i)
			if contains(px, py) then
				pressed_inside = true
				local id = pointer_id or 0
				if not node._pointer_down[id] then
					node.InputBegan:Fire(px, py, id)
					if id == 0 then node.MouseButton1Down:Fire(px, py) end
				end
				node._pointer_down[id] = true
			end
		end

		for i = 1, input.released_count() do
			local px, py, pointer_id = input.released(i)
			local id = pointer_id or 0
			if node._pointer_down[id] then
				node._pointer_down[id] = nil
				node.InputEnded:Fire(px, py, id)
				if id == 0 then node.MouseButton1Up:Fire(px, py) end
				if (node:IsA("TextButton") or node:IsA("ImageButton")) and contains(px, py) then
					node.Activated:Fire(node)
					node.MouseButton1Click:Fire(px, py)
				end
			end
		end
		node._pressed = next(node._pointer_down) ~= nil

		if node:IsA("TextBox") then
			if node._release_focus ~= nil and focused_textbox ~= node then
				node._release_focus = nil
			end
			if node._release_focus ~= nil and focused_textbox == node then
				local submitted = node._release_focus
				focused_textbox = nil
				node.Focused = false
				node._display_text = nil
				node._release_focus = nil
				node.FocusLost:Fire(submitted)
				input.text_stop()
			elseif (pressed_inside or node._capture_focus) and node.TextEditable then
				node._capture_focus = nil
				if focused_textbox and focused_textbox ~= node then
					focused_textbox.Focused = false
					focused_textbox._display_text = nil
					focused_textbox.FocusLost:Fire(false)
				end
				if focused_textbox ~= node then
					focused_textbox = node
					node.Destroying:Once(function()
						if focused_textbox == node then
							focused_textbox = nil
							node.Focused = false
							node._display_text = nil
							input.text_stop()
						end
					end)
					node.AncestryChanged:Connect(function(_, parent)
						if parent == nil and focused_textbox == node then
							focused_textbox = nil
							node.Focused = false
							node._display_text = nil
							input.text_stop()
						end
					end)
					local initial = if node.ClearTextOnFocus then "" else (node.Text or "")
					node.Text = initial
					node.Focused = true
					input.text_start(initial)
					node.FocusGained:Fire()
				end
			elseif focused_textbox == node and input.pressed_count() > 0 and not pressed_inside then
				focused_textbox = nil
				node.Focused = false
				node._display_text = nil
				node.FocusLost:Fire(false)
				input.text_stop()
			end
			if focused_textbox == node then
				node.Text = input.text_value()
				node._display_text = node.Text .. input.text_preedit()
				if not node.MultiLine and input.key_pressed("enter") then
					focused_textbox = nil
					node.Focused = false
					node._display_text = nil
					node.FocusLost:Fire(true)
					input.text_stop()
				end
			end
		end
	end

	apply_list_layout(node, transform)
	local child_parent = children_transform(node, transform)
	if node:IsA("ScreenGui") then child_parent = viewport_transform() end
	for _, child in sorted_children(node) do
		traverse_update(child, dt, child_parent, visible, is_gui or child:IsA("ScreenGui"), clip)
	end
end

local function traverse_draw(node, parent_transform, inherited_visible, inherited_clip, is_gui)
	if node._destroyed then return end
	local visible = inherited_visible and node.Visible ~= false and node.Enabled ~= false
	if not visible then return end
	local transform, size = node_transform(node, parent_transform)
	local clip = inherited_clip
	if is_gui and node:IsA("GuiObject") and node.ClipsDescendants and size then
		clip = intersect(clip, world_rect(transform, size))
		set_clip(clip)
	end
	local draw_node_gui = is_gui or node:IsA("ScreenGui")
	if size then draw_node(node, transform, size, draw_node_gui) end
	local child_parent = children_transform(node, transform)
	for _, child in sorted_children(node) do
		traverse_draw(child, child_parent, visible, clip, draw_node_gui)
	end
	if is_gui and size and node:IsA("ScrollingFrame") then draw_scrollbar(node, transform, size) end
	if is_gui and node:IsA("GuiObject") and node.ClipsDescendants then set_clip(inherited_clip) end
end

function Renderer.set_viewport_size(width, height)
	assert(type(width) == "number" and width >= 0 and width < math.huge, "viewport width must be a finite non-negative number")
	assert(type(height) == "number" and height >= 0 and height < math.huge, "viewport height must be a finite non-negative number")
	viewport_width, viewport_height = width, height
end

function Renderer.update(root, dt)
	traverse_update(root, dt or 0, IDENTITY, true, false, nil)
end

function Renderer.draw_world(root)
	gfx.use_shader()
	gfx.blend("alpha")
	gfx.clip()
	local workspace = root:FindFirstChild("Workspace")
	if workspace then
		for _, child in sorted_children(workspace) do
			traverse_draw(child, IDENTITY, true, nil, false)
		end
	end
end

function Renderer.draw_gui(root)
	gfx.camera_reset()
	gfx.use_shader()
	gfx.blend("alpha")
	gfx.clip()
	local gui_root = root:FindFirstChild("StarterGui")
	if gui_root then
		local screens = sorted_children(gui_root)
		table.sort(screens, function(a, b)
			local da, db = a.DisplayOrder or 0, b.DisplayOrder or 0
			if da ~= db then return da < db end
			return a._id < b._id
		end)
		for _, screen in screens do
			if screen:IsA("ScreenGui") and screen.Enabled then
				local gui_parent = viewport_transform()
				for _, child in sorted_children(screen) do traverse_draw(child, gui_parent, true, nil, true) end
			end
		end
	end
	gfx.camera_reset()
	gfx.clip()
end

function Renderer.draw(root)
	Renderer.draw_world(root)
	Renderer.draw_gui(root)
end

function Renderer.clear_image_cache()
	table.clear(images)
end

function Renderer.focused_textbox()
	return focused_textbox
end

return Renderer
