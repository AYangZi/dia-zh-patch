#!/usr/bin/env python3
"""Discover an official Dia build and audit its archive without executing it."""
import argparse
import hashlib
import json
import plistlib
import re
import sys
import subprocess
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

FEED = "https://releases.diabrowser.com/BoostBrowser-updates.xml"
ORIGIN = "https://releases.diabrowser.com/release/"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
APP = "Dia.app/Contents/"
LOCALES = APP + "Frameworks/ArcCore.framework/Versions/A/Resources/"
BASELINE = ("1.60.1", "92169", "7c185419f0d7e15d0998632ae482b4a27abda21350d901e867e1971b085e800c")


def feed_builds(data):
    records = {}
    for item in ET.fromstring(data).findall("./channel/item"):
        enclosure = item.find("enclosure")
        if enclosure is None:
            continue
        url = enclosure.get("url", "")
        match = re.fullmatch(re.escape(ORIGIN) + r"Dia-(\d+(?:\.\d+){1,3})-(\d+)\.zip", url)
        if not match or item.findtext(SPARKLE + "channel") not in (None, "", "stable"):
            continue
        version, build = match.groups()
        if enclosure.get(SPARKLE + "version") != build:
            raise ValueError("Conflicting official build identifiers")
        record = dict(version=version, build=build, url=url)
        if int(build) in records and records[int(build)] != record:
            raise ValueError("Official feed reused a build number")
        records[int(build)] = record
    if not records:
        raise ValueError("Official stable feed contains no valid builds")
    return [records[build] for build in sorted(records, reverse=True)]


def feed_build(data):
    return feed_builds(data)[0]


def inspect_archive(archive, version, build, *, require_locales=True):
    with zipfile.ZipFile(archive) as bundle:
        info = plistlib.loads(bundle.read(APP + "Info.plist"))
        if (info.get("CFBundleIdentifier"), info.get("CFBundleShortVersionString"),
            info.get("CFBundleVersion")) != ("company.thebrowser.dia", version, build):
            raise ValueError("Official bundle identity does not match the expected build")
        if require_locales:
            for lang in ("zh_CN", "en"):
                if bundle.getinfo(LOCALES + lang + ".lproj/locale.pak").file_size < 500000:
                    raise ValueError("Missing or incomplete Chromium language resources")
        if bundle.getinfo(APP + "MacOS/Dia").file_size <= 0:
            raise ValueError("No Dia executable")
    digest = hashlib.sha256()
    with archive.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    if (version, build) == BASELINE[:2] and digest.hexdigest() != BASELINE[2]:
        raise ValueError("Unexpected checksum for 1.60.1 (92169)")
    return dict(version=version, build=build, archiveSHA256=digest.hexdigest(),
                result="resources-present" if require_locales else "identity-only", runtimeVerified=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("latest")
    commands.add_parser("stable")
    inspect = commands.add_parser("inspect")
    inspect.add_argument("archive", type=Path)
    inspect.add_argument("version")
    inspect.add_argument("build")
    inspect.add_argument("--identity-only", action="store_true")
    args = parser.parse_args()
    if args.command in ("latest", "stable"):
        data = subprocess.check_output(["curl", "--disable", "--fail", "--silent", "--show-error",
                                        "--max-time", "30", "--max-filesize", "2000000", FEED])
        if len(data) > 2_000_000:
            raise ValueError("Unexpectedly large feed")
        record = feed_build(data) if args.command == "latest" else feed_builds(data)[:2]
    else:
        record = inspect_archive(args.archive, args.version, args.build, require_locales=not args.identity_only)
    print(json.dumps(record, separators=(",", ":")))


if __name__ == "__main__":
    try:
        main()
    except (subprocess.CalledProcessError, OSError, KeyError, ValueError, ET.ParseError, zipfile.BadZipFile) as error:
        sys.exit(str(error))
