import contextlib
import json
import pathlib
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "scripts"))
import follow


class FollowTests(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        root = pathlib.Path(stack.enter_context(tempfile.TemporaryDirectory()))
        for key, val in dict(APP=root/"Dia.app", PLIST=root/"agent.plist",
                             SUPPORT=root, STATE=root/"owned.json").items():
            stack.enter_context(patch.object(follow, key, val))
        follow.APP.mkdir()
        follow.PLIST.write_bytes(b"test")
        self.active = stack.enter_context(patch.object(follow, "active", return_value=False))
        self.info = dict(build="92169", cdhash="a" * 40)
        self.installed = stack.enter_context(patch.object(follow, "installed", return_value=self.info))
        self.match = stack.enter_context(patch.object(follow, "verified", return_value={"automatic":"apple-language"}))
        self.value = ["ja"]
        def prefs(op, arg=None):
            if op == "write":
                self.value = arg
            return self.value
        self.pref = stack.enter_context(patch.object(follow, "preference", side_effect=prefs))

    def test_opt_in_and_restore(self):
        follow.tick()
        self.assertEqual(self.value, ["zh-Hans"])
        follow.tick()
        self.assertEqual(json.loads(follow.STATE.read_text())["previous"], ["ja"])
        follow.restore()
        self.assertEqual(self.value, ["ja"])

    def test_keep_manual_change(self):
        follow.tick()
        self.value = ["de"]
        follow.restore()
        self.assertEqual(self.value, ["de"])

    def test_certified_update_and_unsupported_successor(self):
        follow.tick()
        self.info["build"] = "92200"
        follow.tick()
        self.assertEqual(self.value, ["zh-Hans"])
        self.assertEqual(json.loads(follow.STATE.read_text())["build"], "92200")
        self.info["build"] = "92300"
        self.match.side_effect = ValueError("no verified record")
        with self.assertRaises(ValueError):
            follow.tick()
        self.assertEqual(self.value, ["ja"])
        self.assertFalse(follow.STATE.exists())

    def test_interrupted_preference_write_can_retry(self):
        follow.save(follow.STATE, {"build": "92169", "previous": ["ja"], "phase": "pending"})
        follow.tick()
        self.assertEqual(self.value, ["zh-Hans"])
        self.assertEqual(json.loads(follow.STATE.read_text())["phase"], "applied")

    def test_active_or_changed_build_is_skipped(self):
        self.active.return_value = True
        follow.tick()
        self.match.assert_not_called()
        self.active.return_value = False
        self.installed.side_effect = [self.info, dict(build="new", cdhash="b"*40)]
        follow.tick()
        self.assertEqual(self.value, ["ja"])

    def test_unknown_or_core_only_never_changes_language(self):
        self.match.return_value = {"automatic": None}
        follow.tick()
        self.assertEqual(self.value, ["ja"])
        self.match.side_effect = ValueError("no verified record")
        with self.assertRaises(ValueError):
            follow.tick()
        self.assertFalse(follow.STATE.exists())


if __name__ == "__main__":
    unittest.main()
