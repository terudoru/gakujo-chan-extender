import base64
import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest
import xml.etree.ElementTree as ET

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey


ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('macos_appcast', ROOT / 'scripts/macos_appcast.py')
appcast = importlib.util.module_from_spec(spec)
spec.loader.exec_module(appcast)


class MacosAppcastTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix='mbg-appcast-test-')
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)
        self.repo = 'owner/project'
        self.tag = 'v0.80.0-beta.3'
        self.dmg = self.directory / f'MoreBetterGakujo-{self.tag}.dmg'
        self.dmg.write_bytes(b'mock dmg contents')
        self.info_path = self.directory / 'Info.plist'
        self.output = self.directory / 'appcast.xml'
        key = Ed25519PrivateKey.generate()
        self.seed = base64.b64encode(key.private_bytes_raw()).decode('ascii')
        self.public_key = key.public_key()
        self.info = {
            'SUPublicEDKey': base64.b64encode(self.public_key.public_bytes_raw()).decode('ascii'),
            'CFBundleVersion': '95',
            'CFBundleShortVersionString': '0.80.0',
            'LSMinimumSystemVersion': '10.15',
        }

    def write_appcast(self, seed):
        self.info_path.write_bytes(plistlib.dumps(self.info, fmt=plistlib.FMT_BINARY))
        appcast.write_appcast(self.dmg, self.info_path, self.output, self.repo, self.tag, seed)

    def test_appcast_uses_built_version_and_signature_verifies_against_public_key(self):
        self.write_appcast(self.seed)
        items = ET.parse(self.output).findall('channel/item')
        self.assertEqual(len(items), 1)
        item = items[0]
        self.assertEqual(item.findtext(appcast.sparkle('version')), '95')
        self.assertEqual(item.findtext(appcast.sparkle('shortVersionString')), '0.80.0')
        self.assertEqual(item.findtext(appcast.sparkle('minimumSystemVersion')), '10.15')
        enclosure = item.find('enclosure')
        self.assertEqual(enclosure.get('url'),
                         f'https://github.com/{self.repo}/releases/download/{self.tag}/{self.dmg.name}')
        self.assertEqual(enclosure.get('length'), str(self.dmg.stat().st_size))
        signature = base64.b64decode(enclosure.get(appcast.sparkle('edSignature')))
        self.public_key.verify(signature, self.dmg.read_bytes())
        with self.assertRaises(InvalidSignature):
            self.public_key.verify(signature, self.dmg.read_bytes() + b'tampered')

    def test_missing_private_seed_fails_clearly(self):
        with self.assertRaisesRegex(ValueError, 'SPARKLE_ED_PRIVATE_KEY is missing'):
            self.write_appcast('')
        self.assertFalse(self.output.exists())

    def test_missing_public_key_fails_clearly(self):
        del self.info['SUPublicEDKey']
        with self.assertRaisesRegex(ValueError, 'Info.plist SUPublicEDKey is missing'):
            self.write_appcast(self.seed)
        self.assertFalse(self.output.exists())

    def test_a_different_public_key_prevents_appcast_publication(self):
        other_public_key = Ed25519PrivateKey.generate().public_key().public_bytes_raw()
        self.info['SUPublicEDKey'] = base64.b64encode(other_public_key).decode('ascii')
        with self.assertRaisesRegex(ValueError, 'does not match the built app SUPublicEDKey'):
            self.write_appcast(self.seed)
        self.assertFalse(self.output.exists())
