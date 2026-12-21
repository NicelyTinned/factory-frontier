#!/usr/bin/env python3
"""Tests for tools/project.py. Run: python3 tools/test_project.py"""

import tempfile
import tomllib
import unittest
from pathlib import Path

import project


def load_text(text: str) -> dict:
    with tempfile.TemporaryDirectory() as d:
        p = Path(d) / "project.toml"
        p.write_text(text, encoding="utf-8")
        return project.load(p)


class ProjectTests(unittest.TestCase):
    def test_defaults_when_sections_missing(self):
        c = load_text('[app]\nname = "X"\nid = "x"\n')
        self.assertEqual(c["android"]["package"], "com.example.tinyengine")
        self.assertFalse(c["permissions"]["network"])

    def test_rejects_bad_values(self):
        for bad in [
            '[app]\nid = "Bad Id"',
            '[app]\nversion = "1.0"',
            '[android]\npackage = "nodots"',
            '[android]\npackage = "Com.Upper.case"',
            '[android]\nversion_code = 7',
            '[android]\nmin_sdk = 30\ntarget_sdk = 24',
            '[android]\norientation = "sideways"',
            '[android]\ntargets = []',
            '[window]\nwidth = 10',
            '[window]\nresolution = [1]',
            '[permissions]\nnetwork = "yes"',
            "[nope]\nx = 1",
            "[app]\nunknown = 1",
        ]:
            with self.assertRaises(project.ProjectError, msg=bad):
                load_text(bad)

    def test_generated_block_is_valid_toml_and_reflects_config(self):
        c = load_text(
            '[app]\nname = "Space \\"Cats\\""\nid = "space_cats"\nversion = "2.0.1"\n'
            '[android]\npackage = "com.whisker.cats"\norientation = "landscape"\n'
            '[permissions]\nnetwork = true\nextra = ["android.permission.VIBRATE"]\n'
        )
        base = '[package]\nname = "t"\nversion = "0.1.0"\n'
        out = project.render(base, project.generate(c))
        meta = tomllib.loads(out)["package"]["metadata"]["android"]
        self.assertEqual(meta["package"], "com.whisker.cats")
        self.assertEqual(meta["apk_name"], "space_cats")
        self.assertNotIn("version_code", meta)
        self.assertNotIn("version_name", meta)
        self.assertEqual(meta["application"]["label"], 'Space "Cats"')
        self.assertEqual(meta["application"]["activity"][0]["orientation"], "landscape")
        self.assertEqual([p["name"] for p in meta["uses_permission"]],
                         ["android.permission.INTERNET", "android.permission.VIBRATE"])

    def test_no_network_means_no_internet_permission(self):
        c = load_text('[permissions]\nnetwork = false\n')
        meta = tomllib.loads(project.render("", project.generate(c)))["package"]["metadata"]["android"]
        self.assertNotIn("uses_permission", meta)

    def test_render_is_idempotent_and_keeps_the_rest(self):
        c = load_text("")
        base = '[package]\nname = "t"\n\n[profile.release]\nopt-level = 3\n'
        once = project.render(base, project.generate(c))
        twice = project.render(once, project.generate(c))
        self.assertEqual(once, twice)
        self.assertTrue(once.startswith(base.rstrip("\n")))

    def test_repository_cargo_toml_is_in_sync(self):
        c = project.load()
        current = project.CARGO.read_text(encoding="utf-8")
        self.assertEqual(project.render(current, project.generate(c)), current)


if __name__ == "__main__":
    unittest.main()
