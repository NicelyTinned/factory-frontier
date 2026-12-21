local Kit = require("@engine")

-- Engine configuration
engine.config({
    title = "Factory Frontier",
    width = 960,
    height = 640,
    resolution = {960, 640},
    scale_mode = "integer",
})

-- Modules
local game = Kit.Game.new()
local studio = game.studio

local Instance = Kit.Instance
local UDim2 = Kit.UDim2
local Sheet = Kit.Sheet

-- Workspace
local global = Instance.new("Folder", {
    Name = "Global",
    Parent = studio.Workspace,
})

local guis = studio.StarterGui

-- Sprite sheet
local dog_sheet = Sheet.new(
    gfx.image("spr/sleepdog.png", "nearest"),
    29,
    15
)

local dog_animation = Sheet.anim({0, 1}, 1, true)

-- Current screen
local screen = "MainMenu"

-- Screens
local screens = {
    Dogcheck = Instance.new("ScreenGui", {
        Name = "Dogcheck",
        Parent = guis,
        Enabled = false,

        Children = {
            AnnoyingDog = Instance.new("Sprite", {
                Name = "AnnoyingDog",
                AnchorPoint = {x = 0.5, y = 0.5},
                Position = UDim2.fromScale(0.5, 0.5),
                Size = UDim2.fromOffset(29, 15),

                Sheet = dog_sheet,
                Animation = dog_animation,
            }),
        },
    }),

    MainMenu = Instance.new("ScreenGui", {
        Name = "MainMenu",
        Parent = guis,
        Enabled = true,

        Children = {
            test = Instance.new("TextLabel", {
                Text = "hi ok",
                AnchorPoint = {x = 0.5, y = 0.5},
                Position = UDim2.fromScale(0.5, 0.5),
                Size = UDim2.fromScale(0.25, 0.25),
                TextScaled = true,
            }),
        },
    }),
}

-- Screen management
global.OnUpdate = function(_, dt)
    for id, scr in pairs(screens) do
        scr.Enabled = (id == screen)
    end

    if not screens[screen] then
        screens.Dogcheck.Enabled = true
    end
end

-- Miscellaneous GUI
local Misc = Instance.new("ScreenGui", {
    Name = "Misc",
    DisplayOrder = 676767,
    Parent = guis,
})

-- Terminal toggle button
local toggleTerm = Instance.new("ImageButton", {
    Name = "ToggleTerminal",
    Position = UDim2.fromOffset(7, 7),
    Size = UDim2.fromOffset(50, 50),

    Image = "spr/ui/button_term.png",
    Filter = "nearest",
    ImageTransparency = 0.4,
    ImageColor = 0xffffffff,

    AutoButtonColor = true,
    HoverColor = 0xabababff,
    PressedColor = 0x6e6e6eff,

    Parent = Misc,
})

-- Terminal input
local termBox = Instance.new("TextBox", {
    Name = "Terminal",

    AnchorPoint = {x = 0.5, y = 0.5},
    Size = UDim2.fromScale(0.9, 0.05),
    Position = UDim2.fromScale(0.5, 0.9),

    Text = "",
    PlaceholderText = "Lua...",
    ClearTextOnFocus = false,

    BackgroundColor = 0xabababff,
    TextColor = 0xffffffff,
    TextScaled = true,

    Visible = false,
    Parent = Misc,

    Children = {
        Stroke = Instance.new("UIStroke", {
            Color = 0x6e6e6eff,
            Thickness = 3,
        }),
    },
})

-- Toggle terminal
toggleTerm.Activated:Connect(function()
    termBox.Visible = not termBox.Visible

    if termBox.Visible then
        termBox:CaptureFocus()
    else
        termBox:ReleaseFocus()
    end
end)

-- Terminal input handling
termBox.FocusLost:Connect(function(entered)
    if entered then
        engine.eval(termBox.Text)()
    end
end)

-- Host engine hooks
return {
    update = function(dt)
        game:update(dt)
    end,

    draw = function()
        game:draw()
    end,
}
