#!/usr/bin/env python3
"""tiny-engine project tool.

    python3 tools/project.py sync     rewrite the generated block in Cargo.toml
    python3 tools/project.py check    exit 1 if Cargo.toml is out of date (CI)
    python3 tools/project.py show     print the resolved configuration

`game/project.toml` is the single source of truth. cargo-apk2 can only read
Cargo.toml, so the Android packaging section of Cargo.toml is *generated* from
it, between the BEGIN/END markers below. Everything else in Cargo.toml is left
alone. Needs Python 3.11+ (tomllib); no third-party packages.
"""

from __future__ import annotations

import re
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "game" / "project.toml"
CARGO = ROOT / "Cargo.toml"

BEGIN = "# >>> BEGIN GENERATED from game/project.toml (python3 tools/project.py sync) >>>"
END = "# <<< END GENERATED <<<"

ORIENTATIONS = {"unspecified", "landscape", "portrait", "sensor", "user", "reverseLandscape", "reversePortrait"}
SCALE_MODES = {"fit", "integer", "stretch", "fill"}
KNOWN_TARGETS = {"aarch64-linux-android", "armv7-linux-androideabi", "x86_64-linux-android", "i686-linux-android"}

DEFAULTS = {
    "app": {
        "name": "tiny-engine",
        "id": "tinyengine",
        "version": "0.1.0",
        "company": "",
        "description": "",
    },
    "window": {"width": 960, "height": 540, "vsync": True},
    "android": {
        "package": "com.example.tinyengine",
        "version_code": 1,
        "min_sdk": 24,
        "target_sdk": 35,
        "orientation": "unspecified",
        "targets": ["aarch64-linux-android", "armv7-linux-androideabi"],
    },
    "permissions": {"network": False, "audio": True, "extra": []},
}


class ProjectError(Exception):
    pass


def load(path: Path = PROJECT) -> dict:
    try:
        raw = tomllib.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise ProjectError(f"{path} not found")
    except tomllib.TOMLDecodeError as e:
        raise ProjectError(f"{path}: {e}")
    cfg = {k: dict(v) for k, v in DEFAULTS.items()}
    for section, values in raw.items():
        if section not in DEFAULTS:
            raise ProjectError(f"unknown section [{section}] (expected: {', '.join(DEFAULTS)})")
        if not isinstance(values, dict):
            raise ProjectError(f"[{section}] must be a table")
        for key, value in values.items():
            if key not in DEFAULTS[section] and not (section == "window" and key in ("resolution", "scale_mode")):
                raise ProjectError(f"unknown key '{key}' in [{section}]")
            cfg[section][key] = value
    validate(cfg)
    return cfg


def need(cond: bool, msg: str) -> None:
    if not cond:
        raise ProjectError(msg)


def validate(c: dict) -> None:
    a, w, an, p = c["app"], c["window"], c["android"], c["permissions"]
    need(isinstance(a["name"], str) and a["name"].strip(), "[app] name must be a non-empty string")
    need(isinstance(a["id"], str) and re.fullmatch(r"[a-z][a-z0-9_]{0,40}", a["id"]),
         "[app] id must be lowercase letters, digits or '_', start with a letter (max 41 chars)")
    need(isinstance(a["version"], str) and re.fullmatch(r"\d+\.\d+\.\d+([-+][0-9A-Za-z.-]+)?", a["version"]),
         "[app] version must look like 1.2.3")
    need(isinstance(a["company"], str), "[app] company must be a string")
    need(isinstance(a["description"], str), "[app] description must be a string")
    for k in ("width", "height"):
        need(isinstance(w[k], int) and not isinstance(w[k], bool) and 64 <= w[k] <= 16384,
             f"[window] {k} must be an integer between 64 and 16384")
    need(isinstance(w["vsync"], bool), "[window] vsync must be true or false")
    if "resolution" in w:
        r = w["resolution"]
        need(isinstance(r, list) and len(r) == 2 and all(isinstance(n, int) and n > 0 for n in r),
             "[window] resolution must look like [320, 180]")
    if "scale_mode" in w:
        need(w["scale_mode"] in SCALE_MODES, f"[window] scale_mode must be one of {sorted(SCALE_MODES)}")
    need(isinstance(an["package"], str)
         and re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+", an["package"]),
         "[android] package must be a reverse-DNS id like com.mystudio.mygame (lowercase)")
    need(isinstance(an["version_code"], int) and an["version_code"] >= 1, "[android] version_code must be an integer >= 1")
    for k in ("min_sdk", "target_sdk"):
        need(isinstance(an[k], int) and 1 <= an[k] <= 99, f"[android] {k} must be an integer")
    need(an["min_sdk"] <= an["target_sdk"], "[android] min_sdk must be <= target_sdk")
    need(an["orientation"] in ORIENTATIONS, f"[android] orientation must be one of {sorted(ORIENTATIONS)}")
    need(isinstance(an["targets"], list) and an["targets"] and all(t in KNOWN_TARGETS for t in an["targets"]),
         f"[android] targets must be a non-empty list from {sorted(KNOWN_TARGETS)}")
    need(isinstance(p["network"], bool) and isinstance(p["audio"], bool), "[permissions] network/audio must be true or false")
    need(isinstance(p["extra"], list) and all(isinstance(x, str) and re.fullmatch(r"[A-Za-z0-9_.]+", x) for x in p["extra"]),
         "[permissions] extra must be a list of Android permission names")


def q(s: str) -> str:
    """TOML basic string."""
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def generate(c: dict) -> str:
    a, an, p = c["app"], c["android"], c["permissions"]
    perms: list[str] = []
    if p["network"]:
        perms += ["android.permission.INTERNET"]
    perms += [x for x in p["extra"] if x not in perms]

    out = [BEGIN,
           "# Do not edit by hand: change game/project.toml and run the sync command.",
           "[package.metadata.android]",
           f"package = {q(an['package'])}",
           f"apk_name = {q(a['id'])}",
           f"version_code = {an['version_code']}",
           f"version_name = {q(a['version'])}",
           "build_targets = [" + ", ".join(q(t) for t in an["targets"]) + "]",
           "# Luau is C++; its runtime (libc++_shared.so) must ship inside the APK.",
           "include_cplusplus_shared = true",
           "",
           "[package.metadata.android.sdk]",
           f"min_sdk_version = {an['min_sdk']}",
           f"target_sdk_version = {an['target_sdk']}",
           ""]
    for name in perms:
        out += ["[[package.metadata.android.uses_permission]]", f"name = {q(name)}", ""]
    out += ["[package.metadata.android.application]",
            f"label = {q(a['name'])}",
            'theme = "@android:style/Theme.DeviceDefault.NoActionBar.Fullscreen"',
            "",
            "[[package.metadata.android.application.activity]]",
            'name = "android.app.NativeActivity"',
            "exported = true"]
    if an["orientation"] != "unspecified":
        out.append(f"orientation = {q(an['orientation'])}")
    out += ["",
            "[[package.metadata.android.application.activity.meta_data]]",
            'name = "android.app.lib_name"',
            'value = "tiny_engine"',
            "",
            "[[package.metadata.android.application.activity.intent_filter]]",
            'actions = ["android.intent.action.MAIN"]',
            'categories = ["android.intent.category.LAUNCHER"]',
            END]
    return "\n".join(out) + "\n"


# The pre-markers layout of Cargo.toml: everything from this comment banner to EOF.
LEGACY = re.compile(r"\n# -{20,}\n# Android packaging \(cargo-apk2\)\n# -{20,}\n.*\Z", re.S)
BLOCK = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END) + r"\n?", re.S)


def render(cargo_text: str, block: str) -> str:
    if BLOCK.search(cargo_text):
        return BLOCK.sub(lambda _m: block, cargo_text)
    if LEGACY.search(cargo_text):
        banner = "\n# " + "-" * 75 + "\n# Android packaging (cargo-apk2), generated from game/project.toml\n# " + "-" * 75 + "\n"
        return LEGACY.sub(lambda _m: banner + block, cargo_text)
    return cargo_text.rstrip("\n") + "\n\n" + block


def main(argv: list[str]) -> int:
    cmd = argv[0] if argv else "sync"
    try:
        cfg = load()
    except ProjectError as e:
        print(f"project.toml error: {e}", file=sys.stderr)
        return 2
    if cmd == "show":
        for section, values in cfg.items():
            print(f"[{section}]")
            for k, v in values.items():
                print(f"  {k} = {v!r}")
        return 0
    if cmd not in ("sync", "check"):
        print(__doc__)
        return 2
    current = CARGO.read_text(encoding="utf-8")
    wanted = render(current, generate(cfg))
    if cmd == "check":
        if wanted != current:
            print("Cargo.toml is out of date: run `python3 tools/project.py sync` and commit it", file=sys.stderr)
            return 1
        print("Cargo.toml is up to date")
        return 0
    if wanted == current:
        print("Cargo.toml already up to date")
    else:
        CARGO.write_text(wanted, encoding="utf-8")
        print(f"updated {CARGO.name}: {cfg['app']['name']} ({cfg['android']['package']}) v{cfg['app']['version']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
