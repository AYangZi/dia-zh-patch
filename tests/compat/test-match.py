import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "scripts"))
from compatibility import REPO, WORKFLOW, engine_id, identifier, validate


class CompatibilityTests(unittest.TestCase):
    def setUp(self):
        self.expected = dict(version="1.60.1", build="92169", macos="15",
                             arch="arm64", cdhash="1" * 40, engine=engine_id())
        self.record = dict(self.expected, schema=1, mode="core", source="2" * 40, run=100)
        self.run = dict(id=100, head_sha="2" * 40, head_branch="main", path=WORKFLOW,
                        event="schedule", conclusion="success", repository={"full_name": REPO},
                        html_url=f"https://github.com/{REPO}/actions/runs/100")

    def test_success_is_bound_to_exact_client(self):
        self.assertEqual(validate(self.record, self.expected, self.run)["mode"], "core")
        for key in self.expected:
            with self.subTest(key=key), self.assertRaises(ValueError):
                validate(self.record, dict(self.expected, **{key: "wrong"}), self.run)

    def test_unsigned_parameters_cannot_promote(self):
        for key, value in [("head_branch", "test"), ("event", "pull_request"), ("conclusion", None),
                           ("path", ".github/workflows/ci.yml"), ("head_sha", "3" * 40)]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                validate(self.record, self.expected, dict(self.run, **{key: value}))
        with self.assertRaises(ValueError):
            validate(dict(self.record, mode="full"), self.expected, self.run)

    def test_filename_is_never_from_freeform_input(self):
        with self.assertRaises(ValueError):
            identifier("1.60.1", "../bad", "15", "a" * 64)


if __name__ == "__main__":
    unittest.main()
