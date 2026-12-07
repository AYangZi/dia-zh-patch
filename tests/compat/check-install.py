"""Exercise the actual interactive installer on the hosted test desktop."""
import errno
import os
import pty
import select
import subprocess
import sys
import time
from pathlib import Path

installer, inspector, app = sys.argv[1:]
test_page = Path(app).parent / "dia-locale-smoke.html"
test_page.write_text("<title>DiaLocaleSmoke921</title><h1>Offline browser rendering test</h1>")
master, slave = pty.openpty()
with subprocess.Popen([installer, "apply"], stdin=slave, stdout=slave, stderr=slave) as child:
    os.close(slave)
    observed = b""
    checked = False
    passed = False
    try:
        deadline = time.monotonic() + 1100
        while child.poll() is None:
            if time.monotonic() > deadline:
                raise TimeoutError("Timed out waiting for install / GUI validation")
            if not select.select([master], [], [], 1)[0]:
                continue
            try:
                chunk = os.read(master, 8192)
            except OSError as error:
                if error.errno == errno.EIO:
                    break
                raise
            if not chunk:
                break
            sys.stdout.buffer.write(chunk)
            sys.stdout.buffer.flush()
            observed = (observed + chunk)[-8000:]
            if not checked and "以上功能是否正常".encode() in observed:
                checked = True
                try:
                    subprocess.run(["open", "-a", app, str(test_page)], check=True, timeout=20)
                    subprocess.run([inspector, app, "check"], check=True, timeout=90)
                    passed = True
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as err:
                    print(f"GUI acceptance failed: {err}", file=sys.stderr, flush=True)
                finally:
                    os.write(master, b"yes\n" if passed else b"no\n")
        if child.wait(timeout=180) or not passed:
            raise SystemExit("Core runtime acceptance failed")
    finally:
        if child.poll() is None:
            child.terminate()
        os.close(master)
