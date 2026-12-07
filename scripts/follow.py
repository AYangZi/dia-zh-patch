"""Opt-in macOS follower. Only a verified system language preference can be applied silently."""
import json
import os
import plistlib
import subprocess
import sys
import fcntl
from pathlib import Path

from compatibility import installed, save, verified

LABEL = "com.diazhpatch.follow-language"
SUPPORT = Path.home() / "Library/Application Support/DiaZhPatch/follow"
PLIST = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
APP = Path("/Applications/Dia.app")
SCRIPT = Path(__file__).resolve()
LANGUAGES = ["zh-Hans"]
STATE = SUPPORT / "preference.json"


def preference(command, value=None):
    args = ["/usr/bin/osascript", "-l", "JavaScript", str(SCRIPT.with_name("language-preference.jxa")), command]
    if command == "write":
        args.append(json.dumps(value))
    result = subprocess.check_output(args, text=True).strip()
    return json.loads(result) if command == "read" else None


def active():
    result = subprocess.run(["/usr/bin/pgrep", "-x", "Dia"], stdout=subprocess.DEVNULL)
    if result.returncode not in (0, 1):
        raise RuntimeError("Cannot determine if Dia is running")
    return result.returncode == 0


def restore():
    if STATE.exists():
        state = json.loads(STATE.read_text())
        if preference("read") == LANGUAGES:
            preference("write", state["previous"])
        STATE.unlink()


def tick():
    if not PLIST.is_file() or not APP.is_dir() or active():
        return
    before = installed(APP)
    if STATE.exists() and json.loads(STATE.read_text())["build"] != before["build"]:
        restore()
    record = verified(before)
    save(SUPPORT / "last-match.json", record)
    if record.get("automatic") != "apple-language":
        restore()
        return
    if active() or installed(APP) != before:
        return
    current = preference("read")
    previous = current
    if STATE.exists():
        state = json.loads(STATE.read_text())
        if state.get("phase") != "pending":
            return
        previous = state["previous"]
        if current not in (previous, LANGUAGES):
            STATE.unlink()
            return
    elif current == LANGUAGES:
        return
    else:
        save(STATE, {"build": before["build"], "previous": previous, "phase": "pending"})
    if current != LANGUAGES:
        preference("write", LANGUAGES)
    save(STATE, {"build": before["build"], "previous": previous, "phase": "applied"})


def launchctl(*args):
    return subprocess.run(["/bin/launchctl", *args], capture_output=True, text=True)


def enable():
    # Resolve the actual installed checkout or extracted release at opt-in time.
    if not SCRIPT.is_file() or not os.access(sys.executable, os.X_OK):
        raise ValueError("A stable installation of Python 3 and the patch is required")
    if "/AppTranslocation/" in str(SCRIPT):
        raise ValueError("Move the extracted patch to a permanent folder first")
    agent = dict(Label=LABEL, ProgramArguments=[sys.executable, str(SCRIPT), "tick"],
                 RunAtLoad=True, StartInterval=900, ProcessType="Background")
    PLIST.parent.mkdir(parents=True, exist_ok=True)
    domain = "gui/" + str(os.getuid())
    if PLIST.exists() and plistlib.loads(PLIST.read_bytes()).get("Label") != LABEL:
        raise ValueError("LaunchAgent path is already in use")
    if PLIST.exists():
        launchctl("bootout", domain + "/" + LABEL)
    tmp = PLIST.with_suffix(".tmp")
    tmp.write_bytes(plistlib.dumps(agent))
    os.replace(tmp, PLIST)
    result = launchctl("bootstrap", domain, str(PLIST))
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "LaunchAgent could not start")
    print("已开启自动匹配。请保留当前补丁文件夹。")


def main():
    if sys.platform != "darwin":
        raise ValueError("macOS required")
    SUPPORT.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (SUPPORT / "follow.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        action = sys.argv[1]
        if action == "enable":
            enable()
        elif action == "disable":
            launchctl("bootout", "gui/" + str(os.getuid()) + "/" + LABEL)
            PLIST.unlink(missing_ok=True)
            restore()
            print("已关闭自动匹配。")
        elif action == "tick":
            tick()
        else:
            raise ValueError("Expected enable, disable or tick")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
