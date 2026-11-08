#!/usr/bin/env python3
"""Derive AVIF transform fixtures from our own synthetic AVIF (no encoder required)."""
import pathlib
import struct

root = pathlib.Path(__file__).resolve().parents[1] / 'Tests/ViewerCoreTests/Fixtures'
source = (root / 'sample.avif').read_bytes()

def box(kind, payload):
    return struct.pack('>I4s', len(payload) + 8, kind) + payload

def transform(properties):
    delta = sum(len(p) for p in properties) + len(properties)
    def rebuild(data):
        output = b''
        i = 0
        while i < len(data):
            size, kind = struct.unpack_from('>I4s', data, i)
            payload = data[i+8:i+size]
            if kind == b'meta': payload = payload[:4] + rebuild(payload[4:])
            elif kind == b'iprp': payload = rebuild(payload)
            elif kind == b'ipco': payload += b''.join(properties)
            elif kind == b'ipma':
                assert payload.hex() == '000000000000000100010401028304'
                payload = payload[:10] + bytes([4 + len(properties)]) + payload[11:] + bytes(0x80 + 5 + j for j in range(len(properties)))
            elif kind == b'iloc':
                assert payload.hex() == '00000000440000010001000000010000012100000027'
                payload = payload[:14] + struct.pack('>I', 0x121 + delta) + payload[18:]
            output += box(kind, payload)
            i += size
        return output
    return rebuild(source)

(root / 'rotate.avif').write_bytes(transform([box(b'irot', b'\x01')]))
(root / 'mirror.avif').write_bytes(transform([box(b'imir', b'\x01')]))
(root / 'transpose.avif').write_bytes(transform([box(b'irot', b'\x01'), box(b'imir', b'\x00')]))
clap = struct.pack('>8I', 8, 1, 6, 1, (-4) & 0xffffffff, 1, (-3) & 0xffffffff, 1)
(root / 'crop.avif').write_bytes(transform([box(b'clap', clap)]))
