"""Read and write only Dia's per-user AppleLanguages key using macOS defaults."""
import json
import os
import plistlib
import subprocess
import sys

DOMAIN = "company.thebrowser.dia"
KEY = "AppleLanguages"
DEFAULTS = "/usr/bin/defaults"


def read():
    result = subprocess.run([DEFAULTS, "read", DOMAIN, KEY], capture_output=True,
                            env={**os.environ, "LC_ALL": "C"})
    if result.returncode:
        if b"does not exist" in result.stderr:
            return None
        raise ValueError("Could not read Dia's language preference")
    data = subprocess.check_output(["/usr/bin/plutil", "-convert", "xml1", "-o", "-", "--", "-"],
                                   input=result.stdout)
    values = plistlib.loads(data)
    if not isinstance(values, list) or not all(isinstance(value, str) for value in values):
        raise ValueError("Unexpected AppleLanguages value")
    return values


def preference(command, value=None):
    if command == "read":
        return read()
    if command != "write":
        raise ValueError("Invalid preference operation")
    if value is None:
        if read() is not None:
            subprocess.run([DEFAULTS, "delete", DOMAIN, KEY], check=True)
    elif isinstance(value, list) and all(isinstance(x, str) for x in value):
        subprocess.run([DEFAULTS, "write", DOMAIN, KEY, "-array", *value], check=True)
    else:
        raise ValueError("Unexpected AppleLanguages value")
    if read() != value:
        raise ValueError("Dia language preference did not persist")


if __name__ == "__main__":
    print(json.dumps(preference(sys.argv[1], json.loads(sys.argv[2]) if len(sys.argv) == 3 else None),
                     separators=(",", ":")))
