# tinyengine 2D Instance API

This folder contains the Roblox-inspired 2D instance layer. It is a lightweight runtime API, not a clone of Roblox Studio or the full Roblox object model.

## Quick start

```lua
local Kit = require("@engine")
local game = Kit.Game.new()
local studio = game.studio
local Instance = Kit.Instance

local player = game:instance_new("Quad", {
    Name = "Player",
    Position = { x = 160, y = 120 },
    Size = { x = 32, y = 32 },
    Color = 0x44aaffff,
})

player.OnUpdate = function(self, dt)
    self.Rotation += 90 * dt
end

local UDim2 = Kit.UDim2
local ui = game:instance_new("ScreenGui", {
    Name = "HUD",
    Parent = studio.StarterGui,
    Children = {
        Main = Instance.new("Frame", {
            Position = UDim2.fromScale(0.25, 0.2),
            Size = UDim2.fromScale(0.5, 0.6),
            Children = {
                Title = Instance.new("TextLabel", {
                    Text = "hello from tinyengine",
                    Position = UDim2.fromOffset(12, 8),
                    Size = UDim2.new(1, -24, 0, 36),
                }),
            },
        }),
    },
})

-- Index direct children by their Name, or use the lookup methods:
local main = ui.Main
local title = main:FindFirstChild("Title")
local same_title = main:WaitForChild("Title")

-- Set this once the host knows the actual window/drawable dimensions.
game:set_viewport_size(800, 600)

-- Call from the host's normal frame callbacks:
-- game:update(dt)
-- game:draw()
```

`game:instance_new(className, properties, parent)` defaults to `Workspace` when no parent is supplied. `Instance.new(className, properties)` can also be used directly. Set `Parent` to attach an instance to the tree. The optional `Children` field accepts a table of already-created Instances; string keys become child names when the child still has its default class name. Nested `Children` fields can be used to declare a tree in one expression. Direct children can be read by name (`ui.Main`) or looked up with `FindFirstChild`/`WaitForChild`.

`Kit.UDim2.new(xScale, xOffset, yScale, yOffset)`, `UDim2.fromScale(xScale, yScale)`, and `UDim2.fromOffset(xOffset, yOffset)` create scale/offset dimensions. `UDim2` is supported by GUI `Position` and `Size` and resolves against the parent GUI object's size. For scale values directly under a `ScreenGui`, provide the host's drawable dimensions once with `game:set_viewport_size(width, height)` (or `studio:set_viewport_size(width, height)`). Offsets work without this call. `UDim2` scale values resolve to zero until a viewport size is supplied.

## Registered classes

There are **58 registered classes** in `Instance.Classes`.

### Data model and organization

`Instance`, `DataModel`, `Folder`, `Model`, `WorldModel`, `Configuration`, `Attachment`

`Model` and `Attachment` act as 2D transform containers. Their child objects inherit position, rotation, and scale.

### Values and communication

`ValueBase`, `BoolValue`, `IntValue`, `NumberValue`, `StringValue`, `Vector2Value`, `ColorValue`, `ObjectValue`, `BindableEvent`, `BindableFunction`

Value objects expose their data through `.Value` and fire `.Changed` when it changes. A `ValueBase` change callback receives the new value; an ordinary instance `.Changed` callback receives the property name and new value. `BoolValue`, `IntValue`, `NumberValue`, `StringValue`, `Vector2Value`, and `ColorValue` validate their value types. `BindableEvent:Fire(...)` fires its `.Event` signal. `BindableFunction:Invoke(...)` calls `.OnInvoke` and returns its result.

### World objects

`Object`, `Quad`, `Part`, `Circle`, `Ring`, `Line2D`, `Polygon2D`, `Path2D`, `Sprite`, `Text`, `TilemapObject`, `ParticleEmitter`, `Sound`

- `Quad` and `Part`: rectangles or `Shape = "circle" | "ring" | "line" | "rounded"`.
- `Circle`, `Ring`, `Line2D`: convenience shape classes.
- `Polygon2D`, `Path2D`: polyline rendering from `Points`; `Closed` closes the outline. Filled polygon tessellation and curved Bézier paths are not implemented.
- `Sprite`: image/texture or `Sheet` frame, optional `Animation`, UV, flip, and filter properties.
- `Text`: world-space text.
- `TilemapObject`: draws an existing `Tilemap` instance.
- `ParticleEmitter`: CPU particle simulation using the existing particle module.
- `Sound`: wraps the existing audio module. `Play`, `Stop`, `Pause`, `Resume`, and `IsPlaying` are supported. `Playing` reads current playback state and can be assigned to start/stop. Change `Volume`, `PlaybackSpeed`, and `Looped` while playing to update the active voice; set `Bus` before calling `Play`.

### GUI containers and controls

`GuiBase2d`, `LayerCollector`, `ScreenGui`, `GuiObject`, `Frame`, `ScrollingFrame`, `ViewportFrame`, `CanvasGroup`, `TextLabel`, `TextBox`, `TextButton`, `ImageLabel`, `ImageButton`

- `TextBox` supports native text input, placeholder text, multiline mode, focus capture/release, and `FocusGained`/`FocusLost`.
- `TextButton` and `ImageButton` support pointer/touch activation, hover, pressed state, and `Activated`.
- `ScrollingFrame` supports clipping, canvas position/size, mouse-wheel scrolling, scroll direction, and scrollbar drawing. Touch-drag scrolling is not implemented.
- `ViewportFrame` is a clipped 2D child container, not a 3D viewport or independent camera renderer.
- `CanvasGroup` applies inherited group transparency. It does not use an isolated offscreen compositing surface.

### GUI modifiers, layouts, and constraints

`UIComponent`, `UILayout`, `UIConstraint`, `UIListLayout`, `UIGridLayout`, `UITableLayout`, `UIPageLayout`, `UIPadding`, `UICorner`, `UIStroke`, `UIGradient`, `UIScale`, `UIAspectRatioConstraint`, `UISizeConstraint`, `UITextSizeConstraint`

- Layouts: vertical/horizontal list, grid, table-like cells, and page positioning/navigation.
- Modifiers: padding, rounded corners, outlines, two-color gradients, scaling, aspect ratio, min/max size, and text-size limits.
- `UIGradient` currently interpolates between `Color0` and `Color1`; multi-point color sequences are not implemented.
- `UIPageLayout` switches pages immediately; animated page transitions are not implemented.

## Instance tree and common methods

```lua
local folder = Instance.new("Folder", { Name = "Actors", Parent = studio.Workspace })
local actor = Instance.new("Model", { Name = "Hero", Parent = folder })
local body = Instance.new("Quad", { Parent = actor, Position = { x = 10, y = 10 } })

actor:GetChildren()
actor:GetDescendants()
actor:FindFirstChild("Body")
actor:FindFirstChild("Body", true)
actor:FindFirstChildOfClass("Quad")
actor:FindFirstChildWhichIsA("Object", true)
actor:FindFirstAncestor("Actors")
actor:FindFirstAncestorOfClass("Folder")
actor:IsA("Model")
actor:IsDescendantOf(folder)
folder:IsAncestorOf(body)
actor:GetFullName()
actor:GetDebugId()

local copy = actor:Clone()
copy.Parent = folder
copy:Destroy()
folder:ClearAllChildren()
```

`FindFirstChild(name, recursive)` searches direct children and, when `recursive` is true, descendants. `WaitForChild(name)` currently performs the same immediate direct-child lookup as `FindFirstChild(name)`; the engine's script callbacks do not yield, so it does not wait asynchronously.

## Events, properties, and attributes

```lua
local connection = body.Changed:Connect(function(property, value)
    print(property, value)
end)

body:GetPropertyChangedSignal("Position"):Connect(function(value, previous)
    print(value, previous)
end)

body.ChildAdded:Connect(function(child) print(child.Name) end)
body.ChildRemoved:Connect(function(child) print(child.Name) end)
body.DescendantAdded:Connect(function(child) print(child.Name) end)
body.AncestryChanged:Connect(function(instance, parent) print(parent) end)
body.Destroying:Connect(function() print("destroying") end)

body:SetAttribute("Health", 100)
print(body:GetAttribute("Health"))
body:GetAttributeChangedSignal("Health"):Connect(function(value)
    print("health", value)
end)

connection:Disconnect()
```

Available input signals on GUI objects include `InputBegan`, `InputChanged`, `InputEnded`, `MouseEnter`, `MouseLeave`, `MouseButton1Down`, `MouseButton1Up`, and `MouseButton1Click`. `Activated` is fired by `TextButton` and `ImageButton` when a pointer is released inside the control.

## TextBox

```lua
local input = Instance.new("TextBox", {
    Name = "Username",
    Text = "",
    PlaceholderText = "enter a name",
    ClearTextOnFocus = true,
    MultiLine = false,
    TextEditable = true,
    Position = { x = 20, y = 20 },
    Size = { x = 240, y = 42 },
    Parent = ui,
})

input.FocusGained:Connect(function()
    print("focused")
end)

input.FocusLost:Connect(function(enterPressed)
    print("input:", input.Text, "submitted:", enterPressed)
end)

input:CaptureFocus()
input:ReleaseFocus(false)
input:Clear()
```

## Particles and audio

```lua
local emitter = Instance.new("ParticleEmitter", {
    Position = { x = 180, y = 120 },
    Rate = 8,
    Lifetime = 1.2,
    Speed = 80,
    SpeedVariance = 20,
    Direction = -90,
    SpreadAngle = 45,
    Gravity = 40,
    ParticleSize = 6,
    ParticleSizeEnd = 0,
    ParticleColor = 0xffcc55ff,
    ParticleColorEnd = 0xff553300,
    Parent = studio.Workspace,
})
emitter:Emit(30)
emitter:ClearParticles()

local sound = Instance.new("Sound", {
    SoundId = "audio/click.ogg",
    Volume = 0.8,
    PlaybackSpeed = 1,
    Looped = false,
    Parent = studio.SoundService,
})
sound:Play()
```

Particle effects use the CPU particle module and existing `gfx` drawing primitives. Sound paths are passed to the engine's audio loader.

## Shaders

```lua
local shader = Kit.Shader.new([[
fn effect(c: vec4<f32>, f: Frag) -> vec4<f32> {
    let brightness = params.v[0].x;
    return vec4<f32>(c.rgb * brightness, c.a);
}
]])
shader:set(0, 0.85)
player.Shader = shader

local wave = Kit.Shader.from_effect("wave", {
    amplitude = 0.01,
    frequency = 20,
    speed = 3,
})
player.Shader = wave
```

The built-in effect names are `grayscale`, `invert`, `sepia`, `tint`, `vignette`, `scanlines`, `pixelate`, and `wave`. Custom shaders use the engine's existing WGSL fragment shader contract.

## Services

`Studio.new()` creates these folder-like services: `Workspace`, `StarterGui`, `ReplicatedStorage`, `ReplicatedFirst`, `ServerStorage`, `StarterPack`, `StarterPlayer`, `Players`, `Teams`, `Lighting`, and `SoundService`.

Use `studio:GetService("Workspace")` or `game:GetService("Workspace")` to retrieve one. These are local 2D runtime containers, not networked Roblox services.

## Important scope notes

This implementation does not provide Roblox networking/replication, server authority, 3D physics, 3D parts, asset marketplace IDs, a visual drag-and-drop editor, arbitrary Roblox services, or full Roblox GUI parity. Unsupported Roblox properties should not be assumed to work just because a similarly named property exists in Roblox.
