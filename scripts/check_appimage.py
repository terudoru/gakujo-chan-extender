"""Check that the launched Flutter app uses both bundled WebKit helpers."""

import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time


def processes(root):
    # WebKit can be launched from any GLib thread, not just the main one.
    pending = [root]
    seen = set()
    while pending:
        pid = pending.pop()
        if pid in seen:
            continue
        seen.add(pid)
        proc = Path('/proc') / str(pid)
        try:
            yield pid, (proc / 'exe').readlink()
            for children in (proc / 'task').glob('*/children'):
                try:
                    pending.extend(map(int, children.read_text().split()))
                except OSError:
                    continue  # The thread may have exited.
        except OSError:
            continue


def ready(pid, extraction):
    app = Path('usr/lib/morebettergakujo/morebettergakujo_flutter')
    helpers = Path('usr/lib/x86_64-linux-gnu/webkit2gtk-4.1')
    for child, exe in processes(pid):
        if exe.parts[-len(app.parts):] != app.parts:
            continue
        # The runtime may fork or exec AppRun. Use this instance's real
        # executable path, never a process name or an unrelated installation.
        root = exe.parents[len(app.parts) - 1]
        if not root.is_relative_to(extraction):
            continue
        directory = root / helpers
        running = {path for _, path in processes(child)}
        if {directory / 'WebKitWebProcess', directory / 'WebKitNetworkProcess'} <= running:
            return True
    return False


def check(image, log):
    with tempfile.TemporaryDirectory() as temp:
        app = subprocess.Popen([image.resolve()], start_new_session=True,
                               env={**os.environ, 'TMPDIR': temp},
                               stdout=log, stderr=subprocess.STDOUT)
        try:
            # Leave the leader waitable until cleanup so its group ID cannot
            # be recycled even if the runtime exits before its children.
            deadline = time.monotonic() + 90
            while time.monotonic() < deadline:
                if os.waitid(os.P_PID, app.pid, os.WEXITED | os.WNOHANG | os.WNOWAIT):
                    return False
                if ready(app.pid, Path(temp).resolve()):
                    return True
                time.sleep(0.25)
            return False
        finally:
            # The display server, bus and all pre-existing applications are
            # outside this new process group.
            try:
                os.killpg(app.pid, signal.SIGTERM)
                time.sleep(0.5)
                os.killpg(app.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            app.wait()


if __name__ == '__main__':
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    with tempfile.TemporaryFile() as log:
        if not check(Path(sys.argv[1]), log):
            print("The AppImage did not start its bundled WebKit helpers.", file=sys.stderr)
            log.seek(0)
            sys.stderr.buffer.writelines(log.readlines()[-40:])
            sys.exit(1)
    print("AppImage started both bundled WebKit helpers.")
