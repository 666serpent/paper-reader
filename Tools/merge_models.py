"""Joins Core ML packages with the same weights into one multifunction package.

Reads and writes the few protobuf fields it needs, so the model setup does not
depend on coremltools. Every weight and operation is copied unchanged.
"""
import hashlib
import shutil
import struct


def read_varint(data, at):
    value = shift = 0
    while True:
        byte = data[at]
        at += 1
        value |= (byte & 127) << shift
        shift += 7
        if byte < 128:
            return value, at


def varint(value):
    out = bytearray()
    while value > 127:
        out.append(value & 127 | 128)
        value >>= 7
    out.append(value)
    return bytes(out)


def fields(data):
    """Yields (number, wire type, value) for one serialized message."""
    at = 0
    while at < len(data):
        key, at = read_varint(data, at)
        number, wire = key >> 3, key & 7
        if wire == 0:
            value, at = read_varint(data, at)
        elif wire in (1, 2, 5):
            size = 8 if wire == 1 else 4
            if wire == 2:
                size, at = read_varint(data, at)
            value = data[at:at + size]
            at += size
        else:
            raise ValueError(f'Unexpected wire type {wire}')
        yield number, wire, value


def field(number, wire, value):
    head = varint(number << 3 | wire)
    if wire == 0:
        return head + varint(value)
    return head + (varint(len(value)) if wire == 2 else b'') + value


# The path in MIL.proto from a function to every reference into the weight file.
# A map entry holds its message in field 2.
CHILDREN = {
    'function': {3: ('map', 'block'), 4: ('map', 'value')},
    'block': {3: ('one', 'operation'), 4: ('map', 'value')},
    'operation': {2: ('map', 'argument'), 4: ('one', 'block'), 5: ('map', 'value')},
    'argument': {1: ('one', 'binding')},
    'binding': {2: ('one', 'value')},
    'value': {5: ('one', 'file')},
}


def move_weights(data, kind, moved):
    """Copies a message, replacing the offset of every weight it refers to."""
    if kind == 'file':
        return b''.join(field(n, w, moved(v) if n == 2 else v) for n, w, v in fields(data))
    out = []
    for number, wire, value in fields(data):
        form, child = CHILDREN[kind].get(number, (None, None))
        if form == 'one':
            value = move_weights(value, child, moved)
        elif form == 'map':
            value = b''.join(field(n, w, move_weights(v, child, moved) if n == 2 else v) for n, w, v in fields(value))
        out.append(field(number, wire, value))
    return b''.join(out)


class Weights:
    """A weight file: a 64-byte header, then aligned records without repeats."""

    def __init__(self):
        self.data = bytearray(64)
        self.known = {}

    def add(self, source, offset):
        sentinel, kind, size, start, padding = struct.unpack_from('<IIQQQ', source, offset)
        if sentinel != 0xDEADBEEF:
            raise ValueError('Expected a weight record')
        payload = source[start:start + size]
        key = kind, padding, size, hashlib.sha256(payload).digest()
        if key not in self.known:
            self.data += bytes(-len(self.data) % 64)
            at = self.known[key] = len(self.data)
            self.data += struct.pack('<IIQQQ', sentinel, kind, size, at + 64, padding) + bytes(32) + payload
        return self.known[key]

    def file(self):
        return struct.pack('<II', len(self.known), 2) + bytes(self.data[8:])


def merge(sources, target):
    """Writes (function name, package) pairs to target. The first is the default."""
    weights, descriptions, functions, first = Weights(), [], [], None
    for name, package in sources:
        folder = package / 'Data/com.apple.CoreML'
        blob = memoryview((folder / 'weights/weight.bin').read_bytes())
        model = list(fields((folder / 'model.mlmodel').read_bytes()))
        description = next(v for n, _, v in model if n == 2)
        program = next(v for n, _, v in model if n == 502)
        first = first or (model, description, program)
        # A function has its own inputs (1) and outputs (10); the rest is metadata.
        described = [field(1, 2, name.encode())]
        for number, _, value in fields(description):
            if number in (1, 10):
                described.append(field(2 if number == 1 else 3, 2, value))
            elif number != 100:
                raise ValueError(f'Unexpected description field {number}')
        descriptions.append(field(20, 2, b''.join(described)))
        for number, _, value in fields(program):
            if number != 2:
                continue
            entry = {n: v for n, _, v in fields(value)}
            if entry[1] != b'main':
                raise ValueError('Expected one function named main')
            body = move_weights(entry[2], 'function', lambda offset: weights.add(blob, offset))
            functions.append(field(2, 2, field(1, 2, name.encode()) + field(2, 2, body)))
    model, description, program = first
    description = b''.join(descriptions) + field(21, 2, sources[0][0].encode()) + b''.join(field(n, w, v) for n, w, v in fields(description) if n == 100)
    program = b''.join(field(n, w, v) for n, w, v in fields(program) if n == 1) + b''.join(functions) + b''.join(field(n, w, v) for n, w, v in fields(program) if n > 2)
    folder = target / 'Data/com.apple.CoreML'
    (folder / 'weights').mkdir(parents=True)
    # Functions need version 9 of the model specification.
    changed = {1: lambda version: max(9, version), 2: lambda _: description, 502: lambda _: program}
    (folder / 'model.mlmodel').write_bytes(b''.join(field(n, w, changed.get(n, lambda value: value)(v)) for n, w, v in model))
    (folder / 'weights/weight.bin').write_bytes(weights.file())
    shutil.copy(sources[0][1] / 'Manifest.json', target / 'Manifest.json')
