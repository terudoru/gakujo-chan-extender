"""Collect Ubuntu package versions and notices before patching AppImage RPATHs."""

from pathlib import Path
import shutil
import subprocess
import sys


def collect(appdir, bundle):
    # linuxdeploy flattens dependencies into usr/lib under their SONAME.
    # Package file lists include those symlinks as well as the real libraries.
    # Flutter's runner, engine and plugins carry their own flutter_assets/NOTICES.Z.
    flutter = {p.name for p in (bundle / 'lib').iterdir()}
    flutter.add('morebettergakujo_flutter')
    required = set()
    for path in (appdir / 'usr').rglob('*'):
        if path.name in flutter or not path.is_file():
            continue
        with path.open('rb') as source:
            if source.read(4) == b'\x7fELF' or path.name.endswith('.gschema.xml'):
                required.add(path.name)

    owners = {name: set() for name in required}
    for listing in Path('/var/lib/dpkg/info').glob('*.list'):
        for path in listing.read_text().splitlines():
            name = path.rsplit('/', 1)[-1]
            if name in owners and path.startswith(('/lib/', '/usr/lib/', '/usr/share/glib-2.0/')):
                owners[name].add(listing.stem)
    missing = sorted(name for name, packages in owners.items() if not packages)
    if missing:
        raise SystemExit(f'No Ubuntu package for {missing}')

    packages = sorted(set().union(*owners.values()))
    versions = subprocess.check_output(
        ['dpkg-query', '-W', '-f=${binary:Package}\t${Version}\\n', *packages],
        text=True,
    )
    doc = appdir / 'usr/share/doc'
    doc.mkdir(parents=True, exist_ok=True)
    for package in packages:
        name = package.split(':')[0]
        source = Path('/usr/share/doc') / name / 'copyright'
        if not source.is_file() or not source.stat().st_size:
            raise SystemExit(f'Missing copyright for {package}')
        (doc / name).mkdir(exist_ok=True)
        shutil.copyfile(source, doc / name / 'copyright')
    (doc / 'ubuntu-packages.tsv').write_text(versions)
    shutil.copytree('/usr/share/common-licenses', doc / 'common-licenses')


if __name__ == '__main__':
    collect(Path(sys.argv[1]), Path(sys.argv[2]))
