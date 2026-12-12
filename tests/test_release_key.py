"""The release key this tree ships: present, well-formed, and stated in the README."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
from sdv import update as up  # noqa: E402


class ShippedSigners(unittest.TestCase):
    def test_release_signers_in_this_tree_is_valid(self):
        keys = up.trusted_keys(ROOT / "share/release-signers")
        self.assertGreaterEqual(len(keys), 1, "share/release-signers must list at least one valid release key")
        readme = (ROOT / "README.md").read_text()
        updating = (ROOT / "docs/UPDATING.md").read_text()
        for k in keys:
            self.assertIn(k, readme, "the README must state every trusted key's fingerprint")
            self.assertIn(k, updating, "docs/UPDATING.md must state every trusted key's fingerprint")


if __name__ == "__main__":
    unittest.main()
