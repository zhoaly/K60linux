#!/usr/bin/env python3
"""Copy the stock vendor_a logical image from super to a temporary file."""

import hashlib
import os
from pathlib import Path
import struct
import sys


SECTOR = 512
GEOMETRY = 4096
METADATA = 3 * GEOMETRY


def checksum_with_zero_field(data, offset):
    return hashlib.sha256(data[:offset] + bytes(32) + data[offset + 32:]).digest()


def vendor_extents(source, device_size):
    geometry = os.pread(source, GEOMETRY, GEOMETRY)
    magic, size = struct.unpack_from("<II", geometry)
    if magic != 0x616C4467 or not 52 <= size <= GEOMETRY:
        raise RuntimeError("Invalid super geometry")
    if checksum_with_zero_field(geometry[:size], 8) != geometry[8:40]:
        raise RuntimeError("Super geometry checksum mismatch")
    metadata_size, slots = struct.unpack_from("<II", geometry, 40)
    if not 4096 <= metadata_size <= 1 << 20 or not 1 <= slots <= 8:
        raise RuntimeError("Unexpected super metadata geometry")
    # Use primary metadata slot 0. This corresponds to Android slot A.
    metadata = os.pread(source, metadata_size, METADATA)
    signature, major, _minor, header_size = struct.unpack_from("<IHHI", metadata)
    if signature != 0x414C5030 or major != 10 or header_size not in (128, 256):
        raise RuntimeError("Unexpected super metadata header")
    if checksum_with_zero_field(metadata[:header_size], 12) != metadata[12:44]:
        raise RuntimeError("Super header checksum mismatch")
    table_size, = struct.unpack_from("<I", metadata, 44)
    tables = metadata[header_size:header_size + table_size]
    if len(tables) != table_size or hashlib.sha256(tables).digest() != metadata[48:80]:
        raise RuntimeError("Super table checksum mismatch")

    def entries(descriptor, layout):
        offset, count, width = struct.unpack_from("<III", metadata, descriptor)
        if width != struct.calcsize(layout) or offset + count * width > len(tables):
            raise RuntimeError("Unexpected logical partition table layout")
        return list(struct.iter_unpack(layout, tables[offset:offset + count * width]))

    partitions = entries(80, "<36sIIII")
    extents = entries(92, "<QIQI")
    devices = entries(116, "<QIIQ36sI")
    if len(devices) != 1 or devices[0][4].rstrip(b"\0") != b"super":
        raise RuntimeError("Expected a single physical super device")
    vendor = [row for row in partitions if row[0].rstrip(b"\0") == b"vendor_a"]
    if len(vendor) != 1:
        raise RuntimeError("Expected exactly one stock vendor_a partition")
    _, attributes, first, count, _ = vendor[0]
    if attributes & 8 or count == 0 or first + count > len(extents):
        raise RuntimeError("vendor_a is disabled or has missing extents")

    result = []
    for sectors, kind, physical, index in extents[first:first + count]:
        offset, length = physical * SECTOR, sectors * SECTOR
        if kind != 0 or index != 0 or physical < devices[0][0] or offset + length > device_size:
            raise RuntimeError("vendor_a extent extends outside the physical super device")
        result.append((offset, length))
    return result


def main():
    target = Path(sys.argv[1])
    if not target.resolve().is_relative_to("/run"):
        raise ValueError("Use a destination in the RAM-backed /run directory")
    path = Path("/dev/disk/by-partlabel/super").resolve(strict=True)
    sectors = int((Path("/sys/class/block") / path.name / "size").read_text())
    with path.open("rb", buffering=0) as block:
        extents = vendor_extents(block.fileno(), sectors * SECTOR)
        print(f"VENDOR_A={path} EXTENTS={extents}", flush=True)
        initial = os.pread(block.fileno(), 2048, extents[0][0])
        if initial[1080:1082] == b"\x53\xef":
            filesystem = "ext4"
        elif initial[1024:1028] == b"\xe2\xe1\xf5\xe0":
            filesystem = "erofs"
        else:
            raise RuntimeError("Unknown vendor_a filesystem")
        print(f"VENDOR_FILESYSTEM={filesystem}", flush=True)
        with target.open("xb") as output:
            for offset, length in extents:
                while length:
                    data = os.pread(block.fileno(), min(length, 8 << 20), offset)
                    if not data:
                        raise RuntimeError("Short read from vendor_a")
                    output.write(data)
                    offset += len(data)
                    length -= len(data)
    print(f"VENDOR_BYTES={target.stat().st_size}", flush=True)


if __name__ == "__main__":
    main()
