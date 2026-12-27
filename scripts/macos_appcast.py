#!/usr/bin/env python3
"""Sign a release DMG and write its Sparkle appcast."""

import argparse
import base64
import binascii
import os
from pathlib import Path
import plistlib
from urllib.parse import quote
import xml.etree.ElementTree as ET

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import (
    Ed25519PrivateKey,
    Ed25519PublicKey,
)


SPARKLE_NAMESPACE = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
ET.register_namespace('sparkle', SPARKLE_NAMESPACE)


def sparkle(name):
    return f'{{{SPARKLE_NAMESPACE}}}{name}'


def parse_key(value, name):
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f'{name} is missing')
    try:
        key = base64.b64decode(value.strip(), validate=True)
    except (ValueError, binascii.Error):
        raise ValueError(f'{name} must be a base64-encoded 32-byte key') from None
    if len(key) != 32:
        raise ValueError(f'{name} must be a base64-encoded 32-byte key')
    return key


def write_appcast(dmg, info_plist, output, repo, tag, private_seed):
    private_key = Ed25519PrivateKey.from_private_bytes(
        parse_key(private_seed, 'SPARKLE_ED_PRIVATE_KEY'))
    with info_plist.open('rb') as stream:
        info = plistlib.load(stream)
    public_key = Ed25519PublicKey.from_public_bytes(
        parse_key(info.get('SUPublicEDKey'), 'Built app Info.plist SUPublicEDKey'))
    versions = {}
    for plist_key, field in (
        ('CFBundleVersion', 'version'),
        ('CFBundleShortVersionString', 'shortVersionString'),
        ('LSMinimumSystemVersion', 'minimumSystemVersion'),
    ):
        value = info.get(plist_key)
        if not isinstance(value, str) or not value.strip() or '$(' in value:
            raise ValueError(f'Built app Info.plist has no resolved {plist_key}')
        versions[field] = value

    data = dmg.read_bytes()
    if not data:
        raise ValueError('macOS DMG is empty')
    signature = private_key.sign(data)
    try:
        public_key.verify(signature, data)
    except InvalidSignature:
        raise ValueError('SPARKLE_ED_PRIVATE_KEY does not match the built app SUPublicEDKey') from None

    rss = ET.Element('rss', {'version': '2.0'})
    channel = ET.SubElement(rss, 'channel')
    ET.SubElement(channel, 'title').text = 'More Better Gakujo'
    item = ET.SubElement(channel, 'item')
    ET.SubElement(item, 'title').text = versions['shortVersionString']
    for field, value in versions.items():
        ET.SubElement(item, sparkle(field)).text = value
    ET.SubElement(item, 'enclosure', {
        'url': f'https://github.com/{repo}/releases/download/{quote(tag, safe="")}/{quote(dmg.name)}',
        'length': str(len(data)),
        'type': 'application/octet-stream',
        sparkle('edSignature'): base64.b64encode(signature).decode('ascii'),
    })
    ET.indent(rss)
    ET.ElementTree(rss).write(output, encoding='utf-8', xml_declaration=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dmg', type=Path, required=True)
    parser.add_argument('--info-plist', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--repo', required=True)
    parser.add_argument('--tag', required=True)
    args = parser.parse_args()
    try:
        write_appcast(args.dmg, args.info_plist, args.output, args.repo, args.tag,
                      os.environ.get('SPARKLE_ED_PRIVATE_KEY'))
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        parser.exit(1, f'macOS appcast: {error}\n')


if __name__ == '__main__':
    main()
