#!/usr/bin/env python3
"""Fetch only the pinned, hash-verified English Kokoro resources Paper bundles."""
import argparse
import hashlib
from pathlib import Path, PurePosixPath
import shutil
import tarfile
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
PREFIX = 'App/Resources/Models/'
URL = 'https://github.com/Jud/kokoro-coreml/releases/download/models-2026-03-23/kokoro-models.tar.gz'


def digest(path):
    with path.open('rb') as stream:
        value = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()


def setup(root, archive=None, verify_only=False):
    expected = {}
    for line in (ROOT / 'MODEL-SHA256.txt').read_text().splitlines():
        sha, relative = line.split(maxsplit=1)
        if not relative.startswith(PREFIX):
            raise ValueError('Unexpected manifest path')
        member = relative[len(PREFIX):]
        if '..' in PurePosixPath(member).parts or PurePosixPath(member).is_absolute():
            raise ValueError('Unsafe manifest path')
        expected[member] = sha
    target = root / PREFIX
    def valid():
        return all((target / name).is_file() and digest(target / name) == sha for name, sha in expected.items())
    if valid():
        print(f'Verified {len(expected)} model files. Ready for offline speech.')
        return
    if verify_only:
        raise ValueError('Models are missing or changed; run Tools/setup-models.py')
    with tempfile.TemporaryDirectory(prefix='paper-models-') as scratch:
        scratch = Path(scratch)
        if archive is None:
            archive = scratch / 'models.tar.gz'
            print('Downloading pinned Kokoro models (one-time developer setup)…')
            request = urllib.request.Request(URL, headers={'User-Agent': 'Paper-model-setup'})
            with urllib.request.urlopen(request, timeout=120) as response, archive.open('wb') as output:
                shutil.copyfileobj(response, output)
        staged = scratch / 'verified'
        seen = set()
        with tarfile.open(archive, 'r:gz') as package:
            for member in package:
                name = str(PurePosixPath(member.name))
                if name not in expected:
                    continue
                if name in seen or not member.isfile() or member.size > 100_000_000:
                    raise ValueError(f'Invalid model archive member: {name}')
                data = package.extractfile(member)
                if data is None:
                    raise ValueError(f'Missing model archive member: {name}')
                destination = staged / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                with destination.open('wb') as output:
                    shutil.copyfileobj(data, output)
                if digest(destination) != expected[name]:
                    raise ValueError(f'Model checksum mismatch: {name}')
                seen.add(name)
        if seen != set(expected):
            raise ValueError('The archive does not contain every expected model file')
        for name in sorted(expected):
            destination = target / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            if destination.is_symlink() or any(parent.is_symlink() for parent in destination.parents):
                raise ValueError('Model destinations must not be symbolic links')
            shutil.copyfile(staged / name, destination)
    if not valid():
        raise ValueError('Model verification failed after setup')
    print(f'Installed and verified {len(expected)} files. No runtime download is needed.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archive', type=Path, help='Use an already downloaded release archive')
    parser.add_argument('--verify', action='store_true', help='Verify bundled files without downloading')
    parser.add_argument('--root', type=Path, default=ROOT, help=argparse.SUPPRESS)
    args = parser.parse_args()
    setup(args.root, args.archive, args.verify)
