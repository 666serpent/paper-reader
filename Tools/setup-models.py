#!/usr/bin/env python3
"""Fetch, verify and prepare the pinned Kokoro speech models and English voices Paper bundles.

The speech model is published as separate Core ML packages for 3, 7 and 10
seconds of speech. Packages of the same stage hold the same weights, so they are
joined into one model with a function for each length, then compiled by macOS.
Needs about 1 GB of free space and the Swift compiler that comes with Xcode.
"""
import argparse
import hashlib
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import sys
import tarfile
import tempfile

sys.dont_write_bytecode = True
from merge_models import merge

ROOT = Path(__file__).resolve().parent.parent
PREFIX = 'App/Resources/Models/'
SPEECH = 'https://huggingface.co/mattmireles/kokoro-coreml/resolve/0c1d78b47d19f39be6bc0cf0d07316822ae879d4/'
VOICES = 'https://github.com/Jud/kokoro-coreml/releases/download/models-2026-03-23/kokoro-models.tar.gz'
LENGTHS = [('bucket_3s', 3, 120), ('bucket_7s', 7, 280), ('bucket_10s', 10, 400)]
# Each bundled model and the published package or packages it is made of.
MODELS = {
    'kokoro_duration_front': 'kokoro_duration_ane_front_t128',
    'kokoro_duration_back': 'kokoro_duration_back_t128',
    'kokoro_pitch_front': 'kokoro_f0ntrain_front_t{frames}',
    'kokoro_pitch_back': 'kokoro_f0ntrain_ane_back_t{frames}',
    'kokoro_decoder': 'kokoro_decoder_pre_{seconds}s',
    'kokoro_generator': 'kokoro_generator_fold_poly_{seconds}s',
}
PREVIOUS = ['kokoro_frontend.mlmodelc', 'kokoro_backend.mlmodelc']
COMPILER = '''
import CoreML
let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
for package in paths.dropFirst() {
    let compiled = try MLModel.compileModel(at: package)
    try FileManager.default.moveItem(at: compiled, to: paths[0].appendingPathComponent(package.deletingPathExtension().lastPathComponent + ".mlmodelc"))
}
'''


def digest(path):
    with path.open('rb') as stream:
        value = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()


def manifest(name, prefix):
    """The expected SHA-256 of every file, by its path below the prefix."""
    expected = {}
    for line in (ROOT / name).read_text().splitlines():
        sha, relative = line.split(maxsplit=1)
        if not relative.startswith(prefix):
            raise ValueError('Unexpected manifest path')
        member = relative[len(prefix):]
        if '..' in PurePosixPath(member).parts or PurePosixPath(member).is_absolute():
            raise ValueError('Unsafe manifest path')
        expected[member] = sha
    return expected


def missing(folder, expected):
    return [name for name, sha in expected.items() if not (folder / name).is_file() or digest(folder / name) != sha]


def download(jobs):
    """Downloads (address, destination) pairs, several at a time."""
    command = ['curl', '--fail', '--location', '--proto', '=https', '--proto-redir', '=https', '--retry', '3',
               '--user-agent', 'Paper-model-setup', '--create-dirs', '--parallel', '--parallel-max', '4']
    for url, destination in jobs:
        command += ['--output', str(destination), url]
    subprocess.run(command, check=True)


def fetch_voices(target, voices, archive, scratch):
    if archive is None:
        archive = scratch / 'voices.tar.gz'
        print('Downloading the English voices (103 MB)…', flush=True)
        download([(VOICES, archive)])
    staged, seen = scratch / 'voices', set()
    with tarfile.open(archive, 'r:gz') as package:
        for member in package:
            name = str(PurePosixPath(member.name))
            if name not in voices:
                continue
            if name in seen or not member.isfile() or member.size > 100_000_000:
                raise ValueError(f'Invalid voice archive member: {name}')
            destination = staged / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            with destination.open('wb') as output:
                shutil.copyfileobj(package.extractfile(member), output)
            seen.add(name)
    if missing(staged, voices):
        raise ValueError('The archive does not contain every expected voice')
    for name in voices:
        (target / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(staged / name, target / name)


def prepare_models(target, weights, packages, scratch):
    # Verified files stay in .build until the setup succeeds, so a stopped
    # download continues where it ended.
    sources = manifest('MODEL-SOURCES-SHA256.txt', 'coreml/')
    wanted = missing(packages, sources)
    if wanted:
        print(f'Downloading the speech model: {len(wanted)} of {len(sources)} files, up to 426 MB (one-time developer setup)…', flush=True)
        download([(SPEECH + 'coreml/' + name, packages / name) for name in wanted])
    changed = missing(packages, sources)
    if changed:
        raise ValueError(f'Model checksum mismatch: {changed[0]}')
    joined, compiled = scratch / 'joined', scratch / 'compiled'
    joined.mkdir(); compiled.mkdir()
    for name, pattern in MODELS.items():
        if '{' in pattern:
            merge([(function, packages / f'{pattern.format(seconds=seconds, frames=frames)}.mlpackage')
                   for function, seconds, frames in LENGTHS], joined / f'{name}.mlpackage')
        else:
            shutil.copytree(packages / f'{pattern}.mlpackage', joined / f'{name}.mlpackage')
    print('Compiling the speech model…', flush=True)
    (scratch / 'compile.swift').write_text(COMPILER)
    subprocess.run(['xcrun', 'swiftc', str(scratch / 'compile.swift'), '-o', str(scratch / 'compile')], check=True)
    subprocess.run([str(scratch / 'compile'), str(compiled), *(str(joined / f'{name}.mlpackage') for name in MODELS)], check=True)
    if missing(compiled, weights):
        raise ValueError('The compiled models do not match MODEL-SHA256.txt')
    target.mkdir(parents=True, exist_ok=True)
    for name in [*(f'{name}.mlmodelc' for name in MODELS), *PREVIOUS]:
        # Everything in this folder is bundled, so leave no earlier model behind.
        shutil.rmtree(target / name, ignore_errors=True)
        if (compiled / name).is_dir():
            shutil.move(compiled / name, target / name)


def setup(root, archive=None, verify_only=False):
    expected = manifest('MODEL-SHA256.txt', PREFIX)
    voices = {name: sha for name, sha in expected.items() if name.startswith('voices/')}
    weights = {name: sha for name, sha in expected.items() if name not in voices}
    target, packages = root / PREFIX, root / '.build/speech-model-packages'
    if any(path.is_symlink() for path in [target, *target.parents, *(target / name for name in expected), *(target / f'{name}.mlmodelc' for name in MODELS)]):
        raise ValueError('Model destinations must not be symbolic links')

    def models_ready():
        # The compiler's version changes the program files, but not the weights.
        programs = [target / f'{name}.mlmodelc' / part for name in MODELS for part in ('coremldata.bin', 'model.mil')]
        return not missing(target, weights) and all(path.is_file() for path in programs)

    done = not missing(target, voices), models_ready()
    if verify_only and not all(done):
        raise ValueError('Models are missing or changed; run Tools/setup-models.py')
    with tempfile.TemporaryDirectory(prefix='paper-models-') as scratch:
        if not done[0]:
            fetch_voices(target, voices, archive, Path(scratch))
        if not done[1]:
            prepare_models(target, weights, packages, Path(scratch))
    if missing(target, voices) or not models_ready():
        raise ValueError('Model verification failed after setup')
    if not verify_only:
        # Everything in this folder is bundled, so leave no dropped voice behind.
        for path in (target / 'voices').glob('*.bin'):
            if f'voices/{path.name}' not in voices:
                path.unlink()
    shutil.rmtree(packages, ignore_errors=True)
    print(f'Verified {len(MODELS)} models and {len(voices)} voices. Ready for offline speech.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--archive', type=Path, help='Use an already downloaded voice archive')
    parser.add_argument('--verify', action='store_true', help='Verify bundled files without downloading')
    parser.add_argument('--root', type=Path, default=ROOT, help=argparse.SUPPRESS)
    args = parser.parse_args()
    setup(args.root, args.archive, args.verify)
