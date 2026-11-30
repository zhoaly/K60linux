#!/usr/bin/env python3
"""Prepare and rehearse the mondrian split using read-only serial captures."""

import argparse
import base64
import hashlib
import re
import struct
import tempfile
import uuid
import zlib
from dataclasses import dataclass
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


@dataclass
class Table:
    region: bytearray
    sector: int
    origin: int
    lba: int
    alternate: int
    first: int
    last: int
    disk_id: bytes
    count: int
    entry_size: int
    rows_offset: int
    header_offset: int
    header_size: int
    rows: bytes

    @classmethod
    def read(cls, data, sector, origin, lba):
        offset = (lba - origin) * sector
        h = data[offset:offset + sector]
        require(h[:8] == b"EFI PART", f"missing GPT signature at LBA {lba}")
        revision, length, checksum = struct.unpack_from("<III", h, 8)
        require(revision == 0x10000 and 92 <= length <= sector, "unsupported GPT header")
        copy = bytearray(h[:length])
        struct.pack_into("<I", copy, 16, 0)
        require(zlib.crc32(copy) == checksum, f"header CRC mismatch at LBA {lba}")
        here, alternate, first, last, disk_id, rows_lba, count, size, crc = (
            struct.unpack_from("<QQQQ16sQIII", h, 24)
        )
        start = (rows_lba - origin) * sector
        end = start + count * size
        require(here == lba and 0 <= start < end <= len(data) and size == 128,
                "unsupported GPT entry locations or size")
        require(end <= offset or start >= offset + sector, "GPT entries overlap header")
        rows = bytes(data[start:end])
        require(zlib.crc32(rows) == crc, f"entry CRC mismatch at LBA {lba}")
        return cls(bytearray(data), sector, origin, here, alternate, first, last, disk_id,
                   count, size, start, offset, length, rows)

    def with_rows(self, rows):
        data = bytearray(self.region)
        data[self.rows_offset:self.rows_offset + len(rows)] = rows
        offset = self.header_offset
        struct.pack_into("<I", data, offset + 88, zlib.crc32(rows))
        struct.pack_into("<I", data, offset + 16, 0)
        struct.pack_into("<I", data, offset + 16,
                         zlib.crc32(data[offset:offset + self.header_size]))
        return bytes(data)

    def gpt_ranges(self):
        entry_bytes = self.count * self.entry_size
        aligned_bytes = ((entry_bytes + self.sector - 1) // self.sector) * self.sector
        ranges = (("entries", self.rows_offset, aligned_bytes),
                  ("header", self.header_offset, self.sector))
        for _, offset, size in ranges:
            start = self.origin + offset // self.sector
            end = start + size // self.sector - 1
            require(end < self.first or start > self.last, "GPT range overlaps usable LBAs")
            require(offset + size <= len(self.region), "GPT range outside capture")
        return ranges


def partitions(rows):
    found = []
    for offset in range(0, len(rows), 128):
        entry = rows[offset:offset + 128]
        if any(entry[:16]):
            first, last = struct.unpack_from("<QQ", entry, 32)
            label = entry[56:128].decode("utf-16-le").rstrip("\0")
            found.append((offset // 128 + 1, label, first, last))
    return found


def capture(text):
    sector, capacity = map(int, re.search(r"(?m)^GPT_GEOMETRY (\d+) (\d+)$", text).groups())
    head = re.search(r"(?m)^GPT_HEAD\n([A-Za-z0-9+/=\n]+)^GPT_TAIL\n", text).group(1)
    tail = re.search(r"(?m)^GPT_TAIL\n([A-Za-z0-9+/=\n]+)^[a-f0-9]{64} ", text).group(1)
    chunks = [base64.b64decode(encoded.replace("\n", ""), validate=True)
              for encoded in (head, tail)]
    for name, data in zip(("head", "tail"), chunks):
        expected = re.search(rf"(?m)^([a-f0-9]{{64}})\s+/run/gpt-{name}$", text).group(1)
        require(len(data) == 32768 and digest(data) == expected, f"{name} capture is corrupt")
    require(sector in (512, 4096) and capacity == 252853616640, "unexpected disk geometry")
    return sector, capacity, chunks


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("capture", type=Path)
    cli.add_argument("layout", type=Path)
    cli.add_argument("output", type=Path)
    cli.add_argument("--android-gib", type=int, default=32)
    options = cli.parse_args()

    sector, capacity, (head, tail) = capture(options.capture.read_text())
    end = capacity // sector - 1
    tail_origin = (capacity - len(tail)) // sector
    primary = Table.read(head, sector, 0, 1)
    backup = Table.read(tail, sector, tail_origin, end)
    require(primary.alternate == end and backup.alternate == 1, "GPT copy pointers mismatch")
    require((primary.first, primary.last, primary.disk_id, primary.rows) ==
            (backup.first, backup.last, backup.disk_id, backup.rows), "GPT copies disagree")
    existing = partitions(primary.rows)
    live = {(int(n), label, int(start) * 512, int(count) * 512)
            for n, start, count, label in re.findall(
                r"(?m)^sda(\d+) start=(\d+) sectors=(\d+) name=(.+)$", options.layout.read_text())}
    require({(n, label, first * sector, (last - first + 1) * sector)
             for n, label, first, last in existing} == live,
            "raw GPT differs from the kernel inventory")
    number, _, first, last = next(row for row in existing if row[1] == "userdata")
    require(number == 37 and last == max(row[3] for row in existing), "userdata is not last")

    rows = bytearray(primary.rows)
    root_offset = number * 128
    require(root_offset < len(rows) and not any(rows[root_offset:root_offset + 128]),
            "GPT entry 38 is occupied")
    alignment = 1024**2 // sector
    require(options.android_gib > 0, "Android partition size must be positive")
    android_end = first + options.android_gib * 1024**3 // sector
    root_start = ((android_end + alignment - 1) // alignment) * alignment
    root_end = last
    require(first < root_start <= root_end <= last <= primary.last, "partition bounds invalid")
    struct.pack_into("<Q", rows, (number - 1) * 128 + 40, root_start - 1)
    root_id = uuid.uuid5(uuid.UUID(bytes_le=primary.disk_id), "mondrian-ubuntu-root-v1")
    linux = uuid.UUID("0fc63daf-8483-4772-8e79-3d69d8477de4")
    struct.pack_into("<16s16sQQQ72s", rows, root_offset, linux.bytes_le, root_id.bytes_le,
                     root_start, root_end, 0, "ubuntu_root".encode("utf-16-le"))
    expected = [row if row[0] != number else (number, "userdata", first, root_start - 1)
                for row in existing]
    expected.append((38, "ubuntu_root", root_start, root_end))
    require(sorted(partitions(rows)) == sorted(expected), "unexpected partition changes")
    modified = (primary.with_rows(rows), backup.with_rows(rows))
    previous = (head, tail)

    with tempfile.TemporaryFile() as model:
        model.truncate(capacity)
        offsets = (0, capacity - len(tail))
        for offset, data in zip(offsets, previous):
            model.seek(offset)
            model.write(data)
        for regions, expected_rows in ((modified, rows), (previous, primary.rows)):
            for offset, table, data in reversed(list(zip(offsets, (primary, backup), regions))):
                for _, start, length in table.gpt_ranges():
                    model.seek(offset + start)
                    model.write(data[start:start + length])
            for offset, data in zip(offsets, regions):
                model.seek(offset)
                observed = model.read(len(data))
                require(observed == data, "sparse rehearsal readback mismatch")
                origin = offset // sector
                table = Table.read(observed, sector, origin, 1 if not origin else end)
                require(table.rows == expected_rows, "sparse rehearsal did not reproduce entries")

    options.output.mkdir(parents=True, exist_ok=True)
    lines = [
        f"Logical sector size: {sector} bytes",
        f"Physical disk size: {capacity} bytes",
        f"Original userdata: entry 37, LBA {first}–{last}",
        f"Proposed userdata: entry 37, LBA {first}–{root_start - 1}",
        f"Proposed userdata size: {(root_start - first) * sector / 1024**3:.2f} GiB",
        f"Proposed ubuntu_root: entry 38, LBA {root_start}–{root_end}",
        f"Proposed ubuntu_root size: {(root_end - root_start + 1) * sector / 1024**3:.2f} GiB",
        f"Ubuntu PARTUUID: {root_id}",
        "Both GPT copies validated against the live kernel layout.",
        "Original → proposed → original rehearsed on a sparse local image.",
    ]
    for prefix, pair in (("original", previous), ("proposed", modified)):
        for suffix, data in zip(("head", "tail"), pair):
            name = f"{prefix}-{suffix}.bin"
            (options.output / name).write_bytes(data)
            lines.append(f"SHA256 {digest(data)}  {name} (capture region)")
    for side, table, original, proposed in zip(("main", "backup"), (primary, backup),
                                                previous, modified):
        for name, start, length in table.gpt_ranges():
            lba = table.origin + start // sector
            lines.append(f"{side} {name}: start LBA {lba}, {length // sector} sectors")
            for prefix, region in (("original", original), ("proposed", proposed)):
                path = options.output / f"{prefix}-{side}-{name}.bin"
                payload = region[start:start + length]
                path.write_bytes(payload)
                lines.append(f"SHA256 {digest(payload)}  {path.name}")
    report = "\n".join(lines) + "\n"
    (options.output / "gpt-plan.txt").write_text(report)
    print(report, end="")


if __name__ == "__main__":
    main()
