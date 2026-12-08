import importlib.util
import pathlib
import tempfile
import unittest
import zipfile
import plistlib

path = pathlib.Path(__file__).resolve().parents[2] / "scripts" / "dia-build.py"
spec = importlib.util.spec_from_file_location("dia_build", path)
builds = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builds)


def item(version, build, host=builds.ORIGIN, channel="stable", key=None):
    return (f"<item><sparkle:channel>{channel}</sparkle:channel>"
            f'<enclosure url="{host}Dia-{version}-{build}.zip" '
            f'sparkle:version="{key or build}"/></item>')


def feed(*items):
    return ('<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">'
            '<channel>' + ''.join(items) + '</channel></rss>').encode()


class OfficialBuildTests(unittest.TestCase):
    def test_select_latest_official_stable_not_first(self):
        data = feed(item("1.59.0", "91664"), item("1.60.1", "92169"),
                    item("1.61.0", "94000", channel="beta"),
                    item("1.62.0", "95000", host="https://example.com/"))
        self.assertEqual(builds.feed_build(data)["build"], "92169")

    def test_reject_unmatched_build(self):
        with self.assertRaises(ValueError):
            builds.feed_build(feed(item("1.60.1", "92169", key="111")))

    def test_only_distinct_stable_builds_are_selected_for_upgrade(self):
        newest = item("1.60.1", "92169")
        records = builds.feed_builds(feed(newest, item("1.59.0", "91664"), newest,
                                         item("1.60.2", "92400", channel="beta")))
        self.assertEqual([r["build"] for r in records], ["92169", "91664"])
        with self.assertRaisesRegex(ValueError, "reused"):
            builds.feed_builds(feed(newest, item("1.60.2", "92169")))

    def test_reject_unknown_feed(self):
        with self.assertRaises(ValueError):
            builds.feed_build(feed())

    def test_never_promote_on_resources_alone(self):
        with tempfile.TemporaryDirectory() as root:
            archive = pathlib.Path(root) / "test.zip"
            with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
                z.writestr(builds.APP + "Info.plist", plistlib.dumps(dict(
                    CFBundleIdentifier="company.thebrowser.dia",
                    CFBundleShortVersionString="9.0", CFBundleVersion="999")))
                z.writestr(builds.APP + "MacOS/Dia", b"x")
                for lang in ["en", "zh_CN"]:
                    z.writestr(builds.LOCALES + lang + ".lproj/locale.pak", b"x" * 500001)
            self.assertFalse(builds.inspect_archive(archive, "9.0", "999")["runtimeVerified"])
            with self.assertRaises(ValueError):
                builds.inspect_archive(archive, "9.0", "998")

    def test_companion_does_not_need_legacy_resource_layout(self):
        with tempfile.TemporaryDirectory() as root:
            archive = pathlib.Path(root) / "different-structure.zip"
            with zipfile.ZipFile(archive, "w") as z:
                z.writestr(builds.APP + "Info.plist", plistlib.dumps(dict(
                    CFBundleIdentifier="company.thebrowser.dia",
                    CFBundleShortVersionString="9.0", CFBundleVersion="999")))
                z.writestr(builds.APP + "MacOS/Dia", b"fixture")
            identity = builds.inspect_archive(archive, "9.0", "999", require_locales=False)
            self.assertEqual(identity["result"], "identity-only")
            self.assertFalse(identity["runtimeVerified"])
            with self.assertRaises(KeyError):
                builds.inspect_archive(archive, "9.0", "999")


if __name__ == "__main__":
    unittest.main()
