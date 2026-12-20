#!/usr/bin/env python3
"""Generate Factory Frontier's pixel-art building and pipe sprites with Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "spr" / "buildings"
PIPES = ROOT / "spr" / "pipes"
for folder in (BUILD, PIPES):
    folder.mkdir(parents=True, exist_ok=True)

# Tile footprints deliberately differ: sprite dimensions match the real footprint.
SPECS = {
    "coal_extractor": (3, 2),
    "van_depot": (3, 2),
    "wind_turbine": (2, 3),
    "research_center": (3, 2),
    "electric_pole": (1, 1),
    "iron_extractor": (3, 2),
    "smelter": (2, 1),
    "water_pump": (2, 1),
    "water_tank": (1, 2),
    "lamp_post": (1, 1),
    "floodlight": (1, 1),
    "assembler": (3, 2),
    "splitter": (1, 1),
    "foundry": (3, 3),
    "assembly_plant": (4, 3),
    "sorting_hub": (3, 4),
    "coal_extractor_mk2": (3, 2),
    "iron_extractor_mk2": (3, 2),
    "smelter_mk2": (2, 1),
    "wind_turbine_mk2": (2, 3),
    "electric_pole_mk2": (1, 1),
    "water_tank_mk2": (1, 2),
    "water_extractor": (2, 2),
    "water_heater": (2, 1),
    "boiler": (3, 2),
    "steam_turbine": (3, 2),
}

# Pixel-art palette: dark ink outlines, cool steel, aged brass and restrained status lights.
INK = (17, 29, 26, 255)
SHADOW = (7, 15, 13, 210)
EDGE = (72, 87, 79, 255)
STEEL = (91, 111, 106, 255)
STEEL_HI = (141, 158, 145, 255)
STEEL_DK = (42, 57, 53, 255)
BRASS = (180, 135, 72, 255)
BRASS_HI = (231, 190, 112, 255)
GLASS = (91, 170, 177, 255)
GLASS_HI = (173, 232, 224, 255)


def rect(d, box, fill, outline=INK, width=1):
    d.rectangle(box, fill=fill, outline=outline, width=width)


def line(d, points, fill, width=1):
    d.line(points, fill=fill, width=width, joint="curve")


def bolt(d, x, y, color=BRASS_HI):
    d.point((x, y), fill=INK)
    d.point((x, y-1), fill=color)


def base_canvas(tw, th, main, accent):
    w, h = tw * 16, th * 16
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    # Ground shadow and irregular metal foundation.
    d.rectangle((2, h-5, w-2, h-2), fill=SHADOW)
    d.rectangle((1, 3, w-2, h-5), fill=INK)
    d.rectangle((2, 4, w-3, h-6), fill=EDGE)
    d.rectangle((3, 4, w-4, h-7), fill=main)
    d.line((4, 5, w-5, 5), fill=STEEL_HI)
    d.line((4, h-8, w-5, h-8), fill=STEEL_DK)
    # Side rails and corner rivets.
    d.line((3, 7, 3, h-9), fill=STEEL_HI)
    d.line((w-4, 7, w-4, h-9), fill=STEEL_DK)
    for bx, by in ((4, 6), (w-5, 6), (4, h-9), (w-5, h-9)):
        bolt(d, bx, by, accent)
    return im


def build_art(name, tw, th):
    # Select a unique palette per machine; all artwork is hand-drawn at native pixel scale.
    palettes = {
        "coal_extractor": ((91, 72, 57, 255), (190, 124, 67, 255)),
        "van_depot": ((63, 92, 72, 255), (188, 202, 172, 255)),
        "wind_turbine": ((83, 93, 91, 255), (201, 210, 201, 255)),
        "research_center": ((58, 77, 112, 255), (107, 198, 205, 255)),
        "electric_pole": ((107, 79, 50, 255), (231, 190, 112, 255)),
        "iron_extractor": ((77, 99, 78, 255), (181, 153, 101, 255)),
        "smelter": ((115, 62, 43, 255), (255, 139, 66, 255)),
        "water_pump": ((54, 91, 108, 255), (105, 207, 222, 255)),
        "water_tank": ((58, 91, 108, 255), (116, 194, 213, 255)),
        "lamp_post": ((74, 64, 47, 255), (255, 211, 128, 255)),
        "floodlight": ((66, 79, 87, 255), (190, 225, 243, 255)),
        "assembler": ((53, 85, 108, 255), (122, 203, 200, 255)),
        "splitter": ((82, 80, 52, 255), (225, 186, 86, 255)),
        "foundry": ((104, 55, 38, 255), (255, 132, 54, 255)),
        "assembly_plant": ((48, 76, 93, 255), (117, 202, 197, 255)),
        "sorting_hub": ((83, 76, 48, 255), (231, 193, 98, 255)),
        "coal_extractor_mk2": ((77, 68, 58, 255), (228, 172, 91, 255)),
        "iron_extractor_mk2": ((67, 84, 75, 255), (200, 196, 163, 255)),
        "smelter_mk2": ((124, 68, 47, 255), (255, 174, 83, 255)),
        "wind_turbine_mk2": ((76, 91, 87, 255), (179, 225, 214, 255)),
        "electric_pole_mk2": ((77, 91, 91, 255), (155, 224, 211, 255)),
        "water_tank_mk2": ((49, 87, 104, 255), (113, 212, 218, 255)),
        "water_extractor": ((43, 83, 94, 255), (105, 206, 215, 255)),
        "water_heater": ((102, 65, 48, 255), (255, 169, 88, 255)),
        "boiler": ((105, 61, 43, 255), (255, 146, 76, 255)),
        "steam_turbine": ((52, 82, 86, 255), (145, 222, 207, 255)),
    }
    main, accent = palettes[name]
    im = base_canvas(tw, th, main, accent)
    d = ImageDraw.Draw(im)
    w, h = im.size

    if name == "coal_extractor":
        # Deep mining head, coal pit and a short feed conveyor.
        rect(d, (5, 7, 27, 25), (53, 48, 42, 255))
        rect(d, (8, 9, 22, 22), (27, 31, 29, 255))
        d.ellipse((10, 10, 21, 21), fill=(17, 22, 21, 255), outline=(119, 108, 91, 255))
        for px, py in ((13, 13), (17, 12), (15, 17), (19, 18)):
            d.polygon([(px-2,py+1),(px-1,py-2),(px+2,py-1),(px+2,py+2)], fill=(90,86,78,255))
        rect(d, (29, 12, 43, 20), (106, 75, 48, 255))
        line(d, [(29, 11), (43, 11)], BRASS_HI, 2)
        for xx in range(31, 43, 3): line(d, [(xx, 13), (xx, 19)], (42, 38, 32, 255), 1)
        rect(d, (35, 7, 44, 10), (131, 91, 55, 255))
        d.ellipse((36, 7, 42, 13), fill=(54, 46, 37, 255), outline=BRASS)
        d.ellipse((38, 9, 40, 11), fill=(202, 151, 84, 255))
        for xx in range(7, 27, 5): bolt(d, xx, 26)
        d.rectangle((6, 5, 13, 7), fill=(155, 112, 69, 255))

    elif name == "van_depot":
        rect(d, (5, 6, 28, 25), (51, 69, 58, 255))
        rect(d, (7, 8, 26, 23), (94, 119, 91, 255))
        rect(d, (8, 10, 25, 20), (28, 39, 35, 255))
        # loading bay shutters
        for yy in range(12, 20, 2): line(d, [(9, yy), (24, yy)], (122, 145, 112, 255))
        rect(d, (30, 13, 43, 21), (208, 218, 197, 255))
        rect(d, (33, 14, 40, 18), (105, 167, 175, 255))
        d.rectangle((31, 19, 42, 21), fill=(91, 114, 91, 255))
        d.ellipse((32, 20, 36, 24), fill=INK, outline=(171, 183, 166, 255))
        d.ellipse((39, 20, 43, 24), fill=INK, outline=(171, 183, 166, 255))
        line(d, [(31, 13), (42, 13)], (243, 235, 205, 255), 1)
        rect(d, (6, 25, 44, 27), (143, 117, 74, 255), outline=INK)
        for xx in (9, 16, 23): bolt(d, xx, 7)

    elif name == "wind_turbine":
        # Top-down tower base with a central rotor hub. The animated blades pivot
        # around the exact centre, so every rotated footprint stays aligned.
        rect(d, (6, 7, 25, 40), (68, 77, 77, 255))
        rect(d, (8, 9, 23, 38), (108, 119, 111, 255))
        rect(d, (13, 10, 18, 38), (61, 76, 75, 255))
        line(d, [(14, 11), (14, 37)], (177, 187, 174, 255), 1)
        d.ellipse((7, 15, 24, 32), fill=(45, 55, 54, 255), outline=INK)
        d.ellipse((9, 17, 22, 30), fill=(130, 146, 141, 255), outline=STEEL_HI)
        d.ellipse((13, 21, 18, 26), fill=(33, 47, 45, 255), outline=BRASS_HI)
        rect(d, (10, 39, 22, 43), (67, 74, 69, 255))
        for xx in (11, 21): bolt(d, xx, 41)

    elif name == "research_center":
        rect(d, (5, 8, 42, 24), (41, 58, 82, 255))
        rect(d, (7, 10, 40, 22), (61, 92, 128, 255))
        # Glass lab windows and luminous strip.
        for xx in (10, 17, 24, 31):
            rect(d, (xx, 12, xx+4, 19), (28, 55, 79, 255))
            rect(d, (xx+1, 13, xx+2, 16), (111, 208, 218, 255), outline=None)
        line(d, [(8, 21), (39, 21)], (169, 192, 185, 255), 1)
        # Dish array.
        d.ellipse((34, 4, 45, 14), fill=(37, 50, 58, 255), outline=INK)
        d.arc((35, 5, 44, 13), start=195, end=350, fill=(193, 211, 206, 255), width=1)
        line(d, [(39, 12), (36, 17)], BRASS_HI, 1)
        rect(d, (5, 6, 12, 8), (121, 157, 167, 255))
        for xx in (8, 42): bolt(d, xx, 25)

    elif name == "electric_pole":
        # A rusty distribution pole with visible ceramic insulators.
        rect(d, (5, 10, 10, 14), (83, 61, 42, 255))
        rect(d, (7, 3, 9, 13), (126, 87, 49, 255))
        line(d, [(3, 5), (13, 5)], (155, 119, 72, 255), 2)
        for xx in (4, 7, 11, 13):
            d.ellipse((xx-1, 2, xx+1, 5), fill=(213, 218, 197, 255), outline=INK)
        d.ellipse((6, 1, 10, 5), fill=(232, 196, 124, 255), outline=INK)
        rect(d, (6, 12, 10, 14), (66, 54, 44, 255))
        bolt(d, 8, 15)

    elif name == "iron_extractor":
        rect(d, (5, 8, 28, 25), (56, 72, 58, 255))
        rect(d, (7, 10, 25, 22), (95, 111, 78, 255))
        d.polygon([(8,20),(12,13),(18,12),(23,20)], fill=(106, 96, 80, 255), outline=INK)
        for px,py in ((12,17),(17,15),(20,19)):
            d.polygon([(px-2,py+1),(px,py-2),(px+2,py+1)], fill=(172,151,116,255))
        rect(d, (27, 13, 44, 19), (117, 83, 52, 255))
        line(d, [(28, 12), (44, 12)], BRASS_HI, 2)
        for xx in range(30, 44, 4): line(d, [(xx,14),(xx,18)], (44,40,34,255))
        d.ellipse((35, 5, 43, 13), fill=(42, 51, 42, 255), outline=BRASS)
        d.ellipse((38, 8, 40, 10), fill=(191, 157, 95, 255))
        rect(d, (6, 25, 44, 27), (80, 91, 70, 255))

    elif name == "smelter":
        rect(d, (4, 6, 27, 10), (69, 59, 53, 255))
        rect(d, (5, 9, 27, 25), (119, 62, 42, 255))
        rect(d, (8, 12, 24, 23), (63, 42, 35, 255))
        rect(d, (10, 14, 22, 22), (224, 100, 42, 255))
        rect(d, (12, 16, 20, 21), (255, 191, 82, 255), outline=None)
        rect(d, (21, 2, 27, 13), (72, 64, 57, 255))
        rect(d, (22, 3, 26, 8), (162, 115, 71, 255))
        d.rectangle((23, 0, 25, 2), fill=(43, 49, 45, 255))
        line(d, [(6, 25), (27, 25)], (205, 130, 68, 255), 1)
        bolt(d, 7, 7); bolt(d, 25, 7)

    elif name == "water_pump":
        rect(d, (4, 8, 24, 24), (42, 74, 88, 255))
        rect(d, (6, 10, 22, 22), (68, 128, 145, 255))
        d.ellipse((8, 11, 19, 22), fill=(29, 54, 65, 255), outline=(130, 186, 192, 255))
        d.ellipse((11, 14, 16, 19), fill=(101, 197, 213, 255), outline=INK)
        rect(d, (25, 11, 28, 23), (164, 192, 187, 255))
        line(d, [(26, 11), (37, 11), (37, 5), (42, 5)], (101, 202, 220, 255), 3)
        line(d, [(26, 13), (37, 13), (37, 7), (42, 7)], (32, 66, 77, 255), 1)
        d.ellipse((39, 3, 45, 9), fill=(53, 104, 119, 255), outline=INK)
        d.ellipse((41, 5, 43, 7), fill=(161, 231, 232, 255))
        bolt(d, 8, 24); bolt(d, 22, 24)

    elif name == "water_tank":
        # One tile wide and two high: a narrow vertical cylindrical tank.
        d.ellipse((4, 3, 12, 10), fill=(26, 50, 60, 255), outline=INK)
        rect(d, (4, 6, 12, 27), (56, 96, 110, 255))
        d.ellipse((4, 23, 12, 30), fill=(45, 78, 90, 255), outline=INK)
        d.ellipse((5, 4, 11, 9), fill=(114, 171, 182, 255), outline=(30, 49, 55, 255))
        line(d, [(6, 9), (6, 25)], (172, 205, 207, 255), 1)
        line(d, [(10, 10), (10, 24)], (30, 56, 63, 255), 1)
        for yy in (12, 21): line(d, [(3, yy), (13, yy)], (166, 188, 178, 255), 1)
        rect(d, (1, 29, 14, 31), (75, 92, 88, 255))

    elif name == "lamp_post":
        rect(d, (5, 12, 10, 15), (77, 61, 43, 255))
        line(d, [(8, 13), (8, 5), (12, 5)], (134, 103, 62, 255), 2)
        rect(d, (10, 2, 15, 7), (50, 55, 48, 255))
        rect(d, (11, 3, 14, 6), (255, 202, 104, 255))
        d.point((12, 3), fill=(255, 245, 187, 255))
        line(d, [(10, 2), (15, 2)], (201, 177, 129, 255), 1)
        d.rectangle((4, 14, 11, 15), fill=(43, 40, 32, 255))

    elif name == "floodlight":
        rect(d, (4, 10, 12, 14), (61, 72, 78, 255))
        line(d, [(8, 12), (8, 7), (12, 7)], (145, 157, 155, 255), 2)
        d.polygon([(10,3),(15,1),(15,8),(10,7)], fill=(61, 77, 84, 255), outline=INK)
        d.polygon([(12,3),(14,2),(14,6),(12,6)], fill=(173, 221, 236, 255))
        d.point((14,4), fill=(245, 251, 255, 255))
        rect(d, (3, 14, 13, 15), (48, 54, 57, 255))

    elif name == "assembler":
        rect(d, (5, 7, 42, 24), (42, 68, 82, 255))
        rect(d, (7, 9, 40, 21), (70, 111, 127, 255))
        # Workbed with dual gear heads.
        rect(d, (9, 14, 38, 20), (32, 45, 48, 255))
        for cx in (15, 32):
            d.ellipse((cx-5, 7, cx+5, 17), fill=(32, 48, 53, 255), outline=(157, 184, 173, 255))
            d.ellipse((cx-3, 9, cx+3, 15), fill=(197, 174, 104, 255), outline=INK)
            d.ellipse((cx-1, 11, cx+1, 13), fill=(44, 57, 55, 255))
        rect(d, (20, 11, 27, 18), (158, 184, 165, 255))
        rect(d, (21, 12, 26, 16), (50, 73, 77, 255))
        for xx in (9, 38): bolt(d, xx, 23)
        line(d, [(8, 25), (40, 25)], (122, 190, 180, 255), 1)

    elif name == "splitter":
        d.ellipse((3, 3, 12, 12), fill=(37, 43, 37, 255), outline=INK)
        d.ellipse((5, 5, 10, 10), fill=(194, 150, 69, 255), outline=(233, 207, 138, 255))
        d.rectangle((7, 0, 8, 4), fill=(150, 116, 61, 255))
        d.rectangle((7, 11, 8, 15), fill=(150, 116, 61, 255))
        d.rectangle((0, 7, 4, 8), fill=(150, 116, 61, 255))
        d.rectangle((11, 7, 15, 8), fill=(150, 116, 61, 255))
        for px,py in ((7,1),(7,14),(1,7),(14,7)):
            d.point((px,py), fill=(235, 208, 128, 255))

    elif name == "foundry":
        rect(d, (6, 8, 41, 43), (72, 47, 39, 255))
        rect(d, (9, 10, 38, 40), (126, 68, 43, 255))
        # Large furnace door and hot inner core.
        rect(d, (14, 18, 33, 36), (37, 34, 31, 255))
        rect(d, (17, 21, 30, 34), (217, 91, 40, 255))
        rect(d, (19, 24, 28, 33), (255, 185, 75, 255), outline=None)
        rect(d, (11, 5, 19, 16), (71, 66, 57, 255))
        rect(d, (12, 6, 18, 13), (153, 105, 64, 255))
        rect(d, (31, 4, 39, 16), (70, 65, 56, 255))
        rect(d, (32, 5, 38, 13), (150, 100, 61, 255))
        for xx in range(13, 38, 5): line(d, [(xx, 11), (xx, 15)], (42, 43, 40, 255))
        line(d, [(8, 38), (39, 38)], (216, 134, 67, 255), 2)
        for xx in (10, 37): bolt(d, xx, 41)

    elif name == "assembly_plant":
        rect(d, (5, 8, 58, 42), (39, 62, 76, 255))
        rect(d, (7, 10, 56, 39), (67, 101, 116, 255))
        # Long production line with three work bays.
        rect(d, (9, 20, 54, 34), (30, 45, 49, 255))
        for cx in (17, 31, 45):
            rect(d, (cx-5, 12, cx+5, 29), (49, 68, 71, 255))
            rect(d, (cx-4, 13, cx+4, 18), (148, 178, 170, 255))
            d.ellipse((cx-3, 21, cx+3, 27), fill=(198, 168, 91, 255), outline=INK)
            d.ellipse((cx-1, 23, cx+1, 25), fill=(42, 54, 53, 255))
        line(d, [(9, 36), (54, 36)], (121, 201, 190, 255), 1)
        for xx in range(11, 55, 6):
            d.rectangle((xx, 30, xx+2, 32), fill=(157, 184, 169, 255))
        for xx in (9, 54): bolt(d, xx, 40)

    elif name == "sorting_hub":
        rect(d, (6, 7, 41, 57), (69, 62, 43, 255))
        rect(d, (8, 9, 39, 55), (118, 103, 63, 255))
        for yy in (14, 25, 36, 47):
            rect(d, (11, yy, 36, yy+6), (34, 44, 39, 255))
            for xx in range(13, 35, 5):
                rect(d, (xx, yy+2, xx+2, yy+4), (174, 148, 89, 255), outline=None)
            line(d, [(11, yy), (36, yy)], (225, 196, 116, 255), 1)
        for xx in (7, 40):
            for yy in (13, 25, 37, 49):
                d.rectangle((xx, yy, xx+2, yy+3), fill=(170, 185, 153, 255))
        line(d, [(9, 58), (38, 58)], (220, 181, 93, 255), 1)

    elif name == "coal_extractor_mk2":
        # Twin rotary mining heads, reinforced rails and a wider ore/coal feed.
        rect(d, (5, 7, 26, 25), (45, 42, 39, 255))
        for cx in (11, 20):
            d.ellipse((cx-5, 9, cx+3, 19), fill=(26, 30, 28, 255), outline=BRASS_HI)
            d.ellipse((cx-3, 11, cx+1, 17), fill=(105, 99, 85, 255), outline=INK)
            line(d, [(cx-2, 12), (cx+1, 16)], (214, 184, 131, 255), 1)
        rect(d, (28, 9, 44, 22), (119, 82, 51, 255))
        rect(d, (30, 11, 42, 19), (45, 48, 43, 255))
        for xx in range(31, 43, 3): line(d, [(xx, 12), (xx, 18)], (214, 173, 103, 255), 1)
        rect(d, (6, 25, 44, 28), (76, 66, 54, 255))
        for xx in (9, 24, 40): bolt(d, xx, 26, (238, 198, 120, 255))
        d.ellipse((35, 4, 43, 12), fill=(35, 46, 43, 255), outline=BRASS_HI)
        d.ellipse((38, 7, 40, 9), fill=(245, 198, 103, 255))

    elif name == "iron_extractor_mk2":
        # Two silver drill cones on a green reinforced foundation.
        rect(d, (5, 7, 26, 25), (47, 65, 57, 255))
        for cx in (11, 20):
            d.polygon([(cx-4, 19), (cx-3, 11), (cx, 8), (cx+3, 11), (cx+4, 19)], fill=(81, 94, 82, 255), outline=INK)
            d.polygon([(cx-2, 17), (cx, 10), (cx+2, 17)], fill=(199, 196, 168, 255), outline=(74, 82, 73, 255))
            line(d, [(cx-1, 13), (cx+1, 17)], (239, 228, 196, 255), 1)
        rect(d, (28, 10, 44, 21), (102, 91, 66, 255))
        rect(d, (31, 12, 42, 18), (47, 56, 49, 255))
        line(d, [(31, 12), (42, 12)], (218, 199, 154, 255), 2)
        rect(d, (6, 25, 44, 28), (73, 91, 73, 255))
        for xx in (9, 24, 40): bolt(d, xx, 26, (202, 214, 176, 255))

    elif name == "smelter_mk2":
        # Dual furnace doors and paired exhausts in a compact 2x1 block.
        rect(d, (3, 5, 28, 12), (67, 57, 50, 255))
        rect(d, (4, 8, 28, 26), (128, 67, 42, 255))
        for bx in (7, 18):
            rect(d, (bx, 12, bx+8, 23), (48, 39, 35, 255))
            rect(d, (bx+2, 15, bx+6, 21), (237, 117, 48, 255), outline=(39, 34, 31, 255))
            rect(d, (bx+3, 17, bx+5, 20), (255, 201, 100, 255), outline=None)
        rect(d, (24, 1, 29, 11), (66, 61, 55, 255))
        rect(d, (25, 2, 28, 7), (176, 125, 79, 255))
        line(d, [(5, 25), (27, 25)], BRASS_HI, 1)
        bolt(d, 5, 7); bolt(d, 26, 7)

    elif name == "wind_turbine_mk2":
        # Heavier mast cap and a larger hub for the animated rotor overlay.
        rect(d, (5, 6, 26, 42), (57, 74, 73, 255))
        rect(d, (7, 8, 24, 40), (106, 128, 119, 255))
        rect(d, (12, 9, 19, 39), (47, 66, 65, 255))
        line(d, [(15, 8), (15, 40)], (191, 215, 201, 255), 1)
        d.ellipse((5, 14, 26, 35), fill=(36, 53, 53, 255), outline=(185, 213, 204, 255))
        d.ellipse((8, 17, 23, 32), fill=(109, 153, 146, 255), outline=INK)
        d.ellipse((12, 21, 19, 28), fill=(39, 65, 65, 255), outline=BRASS_HI)
        rect(d, (9, 40, 22, 45), (63, 82, 77, 255))
        line(d, [(7, 5), (24, 5)], (196, 223, 210, 255), 2)
        for xx in (9, 22): bolt(d, xx, 43)

    elif name == "electric_pole_mk2":
        # Insulated steel mast with three porcelain caps and a visible ground plate.
        rect(d, (4, 11, 11, 15), (63, 75, 72, 255))
        rect(d, (7, 3, 9, 14), (143, 160, 148, 255))
        line(d, [(2, 5), (14, 5)], (194, 220, 208, 255), 2)
        for xx in (3, 7, 11, 14):
            d.ellipse((xx-1, 1, xx+1, 5), fill=(216, 231, 215, 255), outline=INK)
        d.ellipse((6, 1, 10, 5), fill=(107, 217, 206, 255), outline=INK)
        rect(d, (5, 13, 11, 15), (58, 62, 55, 255))
        bolt(d, 8, 15, (147, 231, 215, 255))

    elif name == "water_tank_mk2":
        # Insulated pressure tank with a cyan liquid window and top gauge.
        d.ellipse((2, 2, 14, 10), fill=(28, 52, 61, 255), outline=INK)
        rect(d, (2, 6, 14, 27), (51, 101, 116, 255))
        d.ellipse((2, 23, 14, 31), fill=(40, 75, 90, 255), outline=INK)
        rect(d, (5, 10, 11, 24), (40, 150, 170, 255), outline=(22, 53, 65, 255))
        rect(d, (6, 12, 8, 22), (166, 235, 228, 255), outline=None)
        line(d, [(3, 9), (13, 9)], (199, 223, 214, 255), 1)
        for yy in (14, 22): line(d, [(2, yy), (14, yy)], (172, 204, 199, 255), 1)
        d.ellipse((6, 1, 10, 7), fill=(36, 56, 60, 255), outline=BRASS_HI)
        d.ellipse((7, 2, 9, 5), fill=(227, 177, 95, 255))
        rect(d, (1, 29, 15, 31), (81, 99, 93, 255))

    elif name == "water_extractor":
        # Compact well head over a blue groundwater basin.
        d.ellipse((3, 9, 28, 29), fill=(30, 53, 59, 255), outline=INK)
        d.ellipse((5, 11, 26, 27), fill=(49, 123, 143, 255), outline=(125, 201, 205, 255))
        d.ellipse((9, 15, 22, 25), fill=(22, 72, 91, 255), outline=(164, 226, 222, 255))
        rect(d, (12, 3, 20, 18), (97, 112, 100, 255))
        rect(d, (13, 4, 19, 15), (57, 77, 72, 255))
        line(d, [(11, 5), (21, 5)], BRASS_HI, 2)
        line(d, [(17, 8), (25, 8), (25, 4), (29, 4)], (124, 217, 222, 255), 3)
        line(d, [(17, 10), (25, 10), (25, 6), (29, 6)], (36, 77, 88, 255), 1)
        d.ellipse((26, 2, 30, 7), fill=(70, 145, 160, 255), outline=INK)
        for xx in (7, 24): bolt(d, xx, 29, (165, 221, 214, 255))

    elif name == "water_heater":
        # Electric immersion coil, pressure shell and temperature gauge.
        rect(d, (4, 7, 27, 25), (72, 72, 60, 255))
        rect(d, (6, 9, 25, 23), (119, 91, 63, 255))
        d.ellipse((8, 10, 22, 22), fill=(44, 50, 45, 255), outline=BRASS_HI)
        for yy in (13, 17, 20):
            line(d, [(11, yy), (18, yy)], (255, 157, 73, 255), 2)
        rect(d, (25, 5, 30, 12), (51, 62, 58, 255))
        d.ellipse((25, 2, 31, 9), fill=(48, 57, 55, 255), outline=BRASS_HI)
        d.arc((26, 3, 30, 8), start=190, end=350, fill=(255, 201, 113, 255), width=1)
        line(d, [(4, 25), (28, 25)], (190, 135, 81, 255), 1)
        bolt(d, 7, 7); bolt(d, 25, 22)

    elif name == "boiler":
        # Pressure vessel, hot combustion chamber and a steam stack with gauge.
        rect(d, (4, 8, 42, 26), (76, 58, 48, 255))
        rect(d, (6, 10, 40, 24), (142, 77, 49, 255))
        d.ellipse((7, 9, 21, 24), fill=(53, 56, 51, 255), outline=BRASS_HI)
        d.ellipse((9, 11, 19, 22), fill=(219, 103, 48, 255), outline=INK)
        d.ellipse((12, 14, 17, 20), fill=(255, 198, 90, 255))
        rect(d, (25, 12, 37, 22), (47, 58, 54, 255))
        for xx in (27, 31, 35): line(d, [(xx, 13), (xx, 21)], (177, 206, 194, 255), 1)
        rect(d, (30, 1, 38, 13), (60, 66, 60, 255))
        rect(d, (32, 2, 36, 9), (153, 174, 161, 255))
        line(d, [(29, 1), (39, 1)], (223, 231, 210, 255), 2)
        d.ellipse((37, 5, 45, 13), fill=(39, 56, 53, 255), outline=BRASS_HI)
        d.ellipse((40, 8, 42, 10), fill=(242, 205, 119, 255))
        for xx in (8, 41): bolt(d, xx, 28)
        line(d, [(6, 27), (42, 27)], (212, 146, 82, 255), 1)

    elif name == "steam_turbine":
        # Turbine housing, intake manifold and a visible condenser return loop.
        rect(d, (4, 8, 42, 25), (43, 68, 70, 255))
        rect(d, (6, 10, 40, 23), (82, 120, 117, 255))
        d.ellipse((11, 9, 29, 26), fill=(34, 49, 51, 255), outline=(174, 220, 205, 255))
        d.ellipse((14, 12, 26, 23), fill=(115, 168, 153, 255), outline=INK)
        d.ellipse((18, 16, 22, 20), fill=(36, 61, 62, 255), outline=BRASS_HI)
        for xx in range(15, 27, 3): line(d, [(xx, 13), (xx+1, 22)], (195, 222, 206, 255), 1)
        rect(d, (30, 11, 39, 20), (42, 62, 68, 255))
        line(d, [(31, 13), (36, 13), (36, 18), (40, 18)], (106, 205, 208, 255), 2)
        line(d, [(5, 5), (13, 5), (13, 9)], (160, 219, 214, 255), 2)
        d.ellipse((3, 3, 8, 8), fill=(49, 97, 106, 255), outline=INK)
        line(d, [(6, 26), (41, 26)], (157, 213, 192, 255), 1)
        for xx in (8, 38): bolt(d, xx, 28, (165, 218, 201, 255))

    # A tiny directional access marking makes rotations legible without labels.
    if name not in ("electric_pole", "lamp_post", "floodlight", "wind_turbine", "water_tank", "splitter"):
        d.polygon([(w-6, h//2-2), (w-2, h//2), (w-6, h//2+2)], fill=(246, 217, 150, 255))
    return im


def save_facings(name, im):
    # Direction order is the game's 0=east, 1=south, 2=west, 3=north convention.
    rotations = {
        "east": im,
        "south": im.transpose(Image.Transpose.ROTATE_270),
        "west": im.transpose(Image.Transpose.ROTATE_180),
        "north": im.transpose(Image.Transpose.ROTATE_90),
    }
    for facing, sprite in rotations.items():
        sprite.save(BUILD / f"{name}_{facing}.png", optimize=True)
    im.save(BUILD / f"{name}.png", optimize=True)


for name, (tw, th) in SPECS.items():
    save_facings(name, build_art(name, tw, th))

# All 16 neighbour masks for both materials. Bit order: east, south, west, north.
def pipe_sprite(channel, mask):
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if channel == "item":
        outer, body, hi, shadow = (25, 31, 29, 255), (143, 99, 62, 255), (220, 174, 109, 255), (78, 55, 39, 255)
    else:
        outer, body, hi, shadow = (20, 31, 37, 255), (67, 139, 158, 255), (153, 220, 229, 255), (33, 77, 91, 255)
    center = (7, 7)
    ends = [(15, 7), (7, 15), (0, 7), (7, 0)]
    for side, end in enumerate(ends):
        if mask & (1 << side):
            d.line((center, end), fill=outer, width=7)
            d.line((center, end), fill=shadow, width=5)
            d.line((center, end), fill=body, width=3)
            if side in (0, 2):
                d.line((center[0], 6, end[0], 6), fill=hi, width=1)
            else:
                d.line((6, center[1], 6, end[1]), fill=hi, width=1)
            # visible ferrule near the tile boundary
            if side == 0: d.line((13, 4, 13, 10), fill=hi, width=1)
            elif side == 2: d.line((2, 4, 2, 10), fill=hi, width=1)
            elif side == 1: d.line((4, 13, 10, 13), fill=hi, width=1)
            else: d.line((4, 2, 10, 2), fill=hi, width=1)
    d.ellipse((3, 3, 11, 11), fill=outer)
    d.ellipse((4, 4, 10, 10), fill=body, outline=hi)
    d.ellipse((6, 6, 8, 8), fill=hi)
    if mask == 0:
        d.ellipse((5, 5, 9, 9), fill=shadow, outline=hi)
    # 1px mounting pins reinforce the industrial pipe-cell silhouette.
    for px, py in ((1,1),(14,1),(1,14),(14,14)):
        d.point((px,py), fill=(104, 111, 100, 255))
    return im

for channel in ("item", "fluid"):
    for mask in range(16):
        pipe_sprite(channel, mask).save(PIPES / f"{channel}_{mask}.png", optimize=True)

print(f"generated {len(SPECS)} building sprite families and 32 pipe connection sprites")
