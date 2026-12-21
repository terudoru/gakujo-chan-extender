"""The AppImage smoke check must identify only the launched bundle's helpers."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from scripts import check_appimage


@unittest.skipUnless(sys.platform == 'linux', 'requires Linux procfs')
class AppImageTest(unittest.TestCase):
    def test_requires_helpers_from_this_process_tree_and_extraction(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp).resolve()
            bundle = root / 'extracted'
            app = bundle / 'usr/lib/morebettergakujo/morebettergakujo_flutter'
            app.parent.mkdir(parents=True)
            shutil.copyfile(sys.executable, app)
            app.chmod(0o755)
            for folder in (bundle, root / 'host'):
                directory = folder / 'usr/lib/x86_64-linux-gnu/webkit2gtk-4.1'
                directory.mkdir(parents=True)
                for name in ('WebKitWebProcess', 'WebKitNetworkProcess'):
                    shutil.copy(shutil.which('sleep'), directory / name)

            def start(folder):
                helpers = folder / 'usr/lib/x86_64-linux-gnu/webkit2gtk-4.1'
                process = subprocess.Popen(
                    [app, '-c', """
import subprocess, sys
children = [subprocess.Popen([path, '30']) for path in sys.argv[1:]]
print('ready', flush=True)
sys.stdin.readline()
for child in children:
    child.terminate()
    child.wait()
""", helpers / 'WebKitWebProcess', helpers / 'WebKitNetworkProcess'],
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                )
                self.addCleanup(process.__exit__, None, None, None)
                self.assertEqual(process.stdout.readline(), b'ready\n')
                return process

            unrelated = start(bundle)
            wrong = start(root / 'host')
            self.assertTrue(check_appimage.ready(unrelated.pid, root))
            self.assertFalse(check_appimage.ready(unrelated.pid, root / 'host'))
            self.assertFalse(check_appimage.ready(wrong.pid, root))
            with tempfile.TemporaryFile() as log:
                self.assertFalse(check_appimage.check(Path('/bin/false'), log))
            self.assertIsNone(unrelated.poll())
            self.assertTrue(check_appimage.ready(unrelated.pid, root))
            self.assertIsNone(wrong.poll())
