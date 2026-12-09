"""Bundled-theme ownership: lib/sdv/themes.py. Pure filesystem, in temp dirs."""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "lib"))
from sdv import themes  # noqa: E402


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def read(path):
    with open(path) as f:
        return f.read()


class Themes(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        self.src = os.path.join(self.root, "src", "stealth")
        self.themes = os.path.join(self.root, "themes")
        os.makedirs(self.themes)
        write(f"{self.src}/colors.toml", "accent = 1\n")
        write(f"{self.src}/backgrounds/1-a.jpg", "A")
        write(f"{self.src}/backgrounds/2-b.jpg", "B")

    def tearDown(self):
        self.tmp.cleanup()

    def snapshot(self):
        out = {}
        for r, _, fs in os.walk(self.themes):
            for f in fs:
                p = os.path.join(r, f)
                out[os.path.relpath(p, self.themes)] = read(p)
        return out

    def test_fresh_install_records_every_file(self):
        r = themes.install(self.src, self.themes, "0.1.0")
        self.assertEqual((r["dir"], r["state"]), ("stealth", "new"))
        with open(f"{self.themes}/stealth/.sandevistan") as f:
            m = json.load(f)
        self.assertEqual(m["bundled"], "stealth")
        self.assertEqual(sorted(m["files"]), ["backgrounds/1-a.jpg", "backgrounds/2-b.jpg", "colors.toml"])

    def test_plan_writes_nothing(self):
        before = self.snapshot()
        themes.plan(self.src, self.themes)
        self.assertEqual(self.snapshot(), before)

    def test_collision_goes_beside_users_theme(self):
        write(f"{self.themes}/stealth/colors.toml", "mine\n")
        r = themes.install(self.src, self.themes)
        self.assertEqual((r["dir"], r["collision"]), ("stealth-sdv", True))
        self.assertEqual(read(f"{self.themes}/stealth/colors.toml"), "mine\n")
        self.assertFalse(os.path.exists(f"{self.themes}/stealth/.sandevistan"))

    def test_both_names_taken_is_blocked_and_writes_nothing(self):
        write(f"{self.themes}/stealth/colors.toml", "mine\n")
        write(f"{self.themes}/stealth-sdv/colors.toml", "also mine\n")
        before = self.snapshot()
        r = themes.install(self.src, self.themes)
        self.assertEqual(r["state"], "blocked")
        self.assertEqual(self.snapshot(), before)

    def test_symlinked_theme_dir_is_never_ours(self):
        real = os.path.join(self.root, "dotfiles-stealth")
        write(f"{real}/.sandevistan", json.dumps({"bundled": "stealth", "files": {}}))
        os.symlink(real, f"{self.themes}/stealth")
        r = themes.install(self.src, self.themes)
        self.assertEqual(r["dir"], "stealth-sdv")
        self.assertEqual(os.listdir(real), [".sandevistan"])

    def test_update_respects_edits_deletions_and_additions(self):
        themes.install(self.src, self.themes)
        d = f"{self.themes}/stealth"
        write(f"{d}/colors.toml", "edited\n")
        os.unlink(f"{d}/backgrounds/1-a.jpg")
        write(f"{d}/backgrounds/9-mine.jpg", "M")
        write(f"{self.src}/colors.toml", "accent = 2\n")      # new release changes it
        write(f"{self.src}/backgrounds/2-b.jpg", "B2")        # and this
        write(f"{self.src}/backgrounds/3-c.jpg", "C")         # and adds this
        r = themes.install(self.src, self.themes)
        self.assertEqual(read(f"{d}/colors.toml"), "edited\n")
        self.assertFalse(os.path.exists(f"{d}/backgrounds/1-a.jpg"))
        self.assertEqual(read(f"{d}/backgrounds/9-mine.jpg"), "M")
        self.assertEqual(read(f"{d}/backgrounds/2-b.jpg"), "B2")
        self.assertEqual(read(f"{d}/backgrounds/3-c.jpg"), "C")
        self.assertEqual(r["keep_modified"], ["colors.toml"])
        self.assertEqual(r["keep_deleted"], ["backgrounds/1-a.jpg"])
        # Still treated as modified on the next update, too.
        r2 = themes.install(self.src, self.themes)
        self.assertEqual(r2["keep_modified"], ["colors.toml"])

    def test_release_dropping_a_file_removes_it_only_if_unmodified(self):
        themes.install(self.src, self.themes)
        d = f"{self.themes}/stealth"
        write(f"{d}/backgrounds/2-b.jpg", "edited")
        os.unlink(f"{self.src}/backgrounds/1-a.jpg")
        os.unlink(f"{self.src}/backgrounds/2-b.jpg")
        r = themes.install(self.src, self.themes)
        self.assertEqual(r["remove"], ["backgrounds/1-a.jpg"])
        self.assertFalse(os.path.exists(f"{d}/backgrounds/1-a.jpg"))
        self.assertEqual(read(f"{d}/backgrounds/2-b.jpg"), "edited")

    def test_legacy_empty_marker_is_ours_but_conservative(self):
        d = f"{self.themes}/stealth"
        write(f"{d}/.sandevistan", "")
        write(f"{d}/colors.toml", "accent = 1\n")          # identical to bundle
        write(f"{d}/backgrounds/1-a.jpg", "old wallpaper")  # unknown provenance
        r = themes.install(self.src, self.themes)
        self.assertEqual((r["dir"], r["state"]), ("stealth", "ours"))
        self.assertEqual(r["keep_modified"], ["backgrounds/1-a.jpg"])
        self.assertEqual(read(f"{d}/backgrounds/1-a.jpg"), "old wallpaper")

    def test_remove_keeps_user_files_and_drops_the_rest(self):
        themes.install(self.src, self.themes)
        d = f"{self.themes}/stealth"
        write(f"{d}/colors.toml", "edited\n")
        write(f"{d}/backgrounds/9-mine.jpg", "M")
        r = themes.remove(self.themes, "stealth")
        self.assertEqual(sorted(r["kept"]), ["backgrounds/9-mine.jpg", "colors.toml"])
        self.assertFalse(os.path.exists(f"{d}/backgrounds/1-a.jpg"))
        self.assertFalse(os.path.exists(f"{d}/.sandevistan"))
        self.assertFalse(r["dir_removed"])

    def test_remove_untouched_theme_removes_directory(self):
        themes.install(self.src, self.themes)
        r = themes.remove(self.themes, "stealth")
        self.assertTrue(r["dir_removed"])
        self.assertFalse(os.path.exists(f"{self.themes}/stealth"))

    def test_remove_refuses_a_theme_that_isnt_ours(self):
        write(f"{self.themes}/stealth/colors.toml", "mine\n")
        r = themes.remove(self.themes, "stealth")
        self.assertEqual(r["state"], "not-ours")
        self.assertEqual(read(f"{self.themes}/stealth/colors.toml"), "mine\n")

    def test_manifest_cannot_escape_the_theme_dir(self):
        d = f"{self.themes}/stealth"
        victim = os.path.join(self.root, "victim")
        write(victim, "keep")
        sha = themes.sha256(victim)
        write(f"{d}/.sandevistan", json.dumps({"bundled": "stealth", "files": {"../../victim": sha}}))
        with self.assertRaises(ValueError):
            themes.remove(self.themes, "stealth")
        self.assertEqual(read(victim), "keep")


if __name__ == "__main__":
    unittest.main()
