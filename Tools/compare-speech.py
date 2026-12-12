#!/usr/bin/env python3
"""Make local 1x/2x/3x/5x speech samples with the app's pinned Sonic source.
Usage: python3 Tools/compare-speech.py Bella-sample.wav /path/to/audio-review
No downloads or Python packages are needed. Audio output is not committed.
"""
import argparse
import array
import ctypes as c
from pathlib import Path
import struct
import subprocess
import tempfile
import wave

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source', type=Path)
parser.add_argument('output', type=Path)
args = parser.parse_args()
raw = args.source.read_bytes()
assert raw[:4] == b'RIFF' and raw[8:12] == b'WAVE', 'Expected a WAV file'
offset = 12
fmt = payload = None
while offset + 8 <= len(raw):
    kind, length = struct.unpack_from('<4sI', raw, offset)
    start = offset + 8
    if kind == b'fmt ': fmt = raw[start:start + length]
    if kind == b'data':
        # Older smoke samples had an unfinalized zero-length header.
        payload = raw[start:start + length] if length else raw[start:]
        break
    offset = start + length + (length % 2)
assert fmt and payload, 'WAV must contain audio'
tag, channels, sample_rate = struct.unpack_from('<HHI', fmt)
bits = struct.unpack_from('<H', fmt, 14)[0]
assert channels == 1 and sample_rate == 24000, 'Use 24 kHz mono source speech'
if tag == 3 and bits == 32:
    floats = array.array('f', payload)
    values = array.array('h', (int(max(-1, min(1, x)) * 32767) for x in floats))
elif tag == 1 and bits == 16:
    values = array.array('h', payload)
else:
    raise ValueError('Use float32 or signed 16-bit PCM WAV')
assert values and max(abs(x) for x in values) > 32, 'No audible speech'
args.output.mkdir(parents=True, exist_ok=True)
def write(name, data):
    with wave.open(str(args.output / name), 'wb') as file:
        file.setnchannels(1); file.setsampwidth(2); file.setframerate(sample_rate)
        file.writeframes(data)
write('paper-voice-1x.wav', values.tobytes())
root = Path(__file__).resolve().parent.parent / 'Packages/ReadingKit/Vendor/Sonic'
with tempfile.TemporaryDirectory(prefix='paper-speech-') as temporary:
    binary = Path(temporary) / 'libsonic.dylib'
    subprocess.run(['clang', '-O2', '-dynamiclib', str(root / 'sonic.c'), '-I' + str(root / 'include'), '-o', str(binary)], check=True)
    lib = c.CDLL(str(binary))
    lib.sonicCreateStream.argtypes = [c.c_int, c.c_int]; lib.sonicCreateStream.restype = c.c_void_p
    for name in ['sonicSetSpeed', 'sonicSetPitch', 'sonicSetRate']:
        getattr(lib, name).argtypes = [c.c_void_p, c.c_float]
    lib.sonicSetQuality.argtypes = [c.c_void_p, c.c_int]
    for name in ['sonicWriteShortToStream', 'sonicReadShortFromStream']:
        getattr(lib, name).argtypes = [c.c_void_p, c.POINTER(c.c_short), c.c_int]
    for name in ['sonicSamplesAvailable', 'sonicFlushStream', 'sonicDestroyStream']:
        getattr(lib, name).argtypes = [c.c_void_p]
    pcm = (c.c_short * len(values))(*values)
    for rate in [2, 3, 5]:
        stream = lib.sonicCreateStream(sample_rate, 1)
        assert stream, 'Could not allocate Sonic stream'
        try:
            lib.sonicSetSpeed(stream, float(rate)); lib.sonicSetPitch(stream, 1); lib.sonicSetRate(stream, 1); lib.sonicSetQuality(stream, 1)
            assert lib.sonicWriteShortToStream(stream, pcm, len(values))
            assert lib.sonicFlushStream(stream)
            count = lib.sonicSamplesAvailable(stream)
            output = (c.c_short * count)()
            read = lib.sonicReadShortFromStream(stream, output, count)
            assert read > 0
            write('paper-voice-' + str(rate) + 'x.wav', bytes(output)[:read * 2])
            print(str(rate) + 'x: ' + str(round(read / sample_rate, 3)) + ' seconds')
        finally:
            lib.sonicDestroyStream(stream)
print('Reference: ' + str(round(len(values) / sample_rate, 3)) + ' seconds; ' + str(args.output.resolve()))
