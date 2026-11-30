#!/usr/bin/env python3
"""Plan a boot_b success flag update from a validated active-B capture."""

import argparse
import base64
import gzip
import hashlib
import re
import runpy
import struct
import zlib
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    helpers = runpy.run_path(str(Path(__file__).with_name("plan-internal-gpt.py")))
    Table, require = helpers["Table"], helpers["require"]
    report = args.capture.read_text()
    require(re.search(r"(?m)^ROOT_FS=ext4$", report) and
            re.search(r"(?m)^SYSTEM_STATE=running$", report) and
            re.search(r"(?m)^FAILED_UNITS=0$", report), "Ubuntu health not verified")
    require(re.search(r"(?m)^BOOT_B_IMAGE 44f6fe6c0a7f2b498af0eda0d16fd1f6cd6314d22143799429006f12e883b892 ", report),
            "boot_b candidate digest mismatch")
    geometry = re.search(r"(?m)^GPT_GEOMETRY (\d+) (\d+)$", report)
    require(geometry and tuple(map(int, geometry.groups())) == (4096, 2923429888),
            "boot LUN geometry mismatch")
    regions = []
    for name, boundary in (("head", "^GPT_TAIL"), ("tail", "^[a-f0-9]{64} ")):
        text = re.search(r"(?m)^GPT_" + name.upper() + r"\n([A-Za-z0-9+/=\n]+)" + boundary, report)[1]
        raw = gzip.decompress(base64.b64decode(text.replace("\n", ""), validate=True))
        expected = re.search(rf"(?m)^([a-f0-9]{{64}}) +/run/gpt-{name}$", report)[1]
        require(len(raw) == 32768 and hashlib.sha256(raw).hexdigest() == expected,
                f"{name} capture SHA mismatch")
        regions.append(raw)
    primary = Table.read(regions[0], 4096, 0, 1)

    # ABL can leave the backup entry CRC stale while decrementing boot_b tries.
    # Validate its header independently, then parse a CRC-repaired local copy.
    repaired = bytearray(regions[1])
    header_offset = 28672
    header_size, header_crc = struct.unpack_from("<II", repaired, header_offset + 12)
    require(92 <= header_size <= 4096, "invalid backup header length")
    header = bytearray(repaired[header_offset:header_offset + header_size])
    struct.pack_into("<I", header, 16, 0)
    require(zlib.crc32(header) == header_crc, "backup header CRC mismatch")
    rows_lba, count, size, old_crc = struct.unpack_from("<QIII", repaired, header_offset + 72)
    require((rows_lba, count, size) == (713723, 96, 128), "backup table layout changed")
    rows_offset = (rows_lba - 713720) * 4096
    actual_crc = zlib.crc32(repaired[rows_offset:rows_offset + count * size])
    struct.pack_into("<I", repaired, header_offset + 88, actual_crc)
    struct.pack_into("<I", repaired, header_offset + 16, 0)
    struct.pack_into("<I", repaired, header_offset + 16,
                     zlib.crc32(repaired[header_offset:header_offset + header_size]))
    backup = Table.read(repaired, 4096, 713720, 713727)
    require(primary.disk_id == backup.disk_id and primary.alternate == 713727
            and backup.alternate == 1 and primary.first == backup.first
            and primary.last == backup.last, "GPT copies describe different disks")
    names = {name: (index, first, last) for index, name, first, last
             in helpers["partitions"](primary.rows)}
    require(names["boot_b"] == (43, 456747, 505898) and
            names["boot_a"] == (14, 131334, 180485), "boot boundaries changed")
    offset = 42 * 128 + 48
    before = struct.unpack_from("<Q", primary.rows, offset)[0]
    backup_flags = struct.unpack_from("<Q", backup.rows, offset)[0]
    require(before == 0x0037000000000000 and
            backup_flags in (before, 0x003f000000000000), "unexpected active-B attributes")
    normalized = bytearray(backup.rows)
    struct.pack_into("<Q", normalized, offset, before)
    require(normalized == primary.rows, "unexpected main/backup partition difference")
    rows = bytearray(primary.rows)
    struct.pack_into("<Q", rows, offset, before | (1 << 54))
    args.output.mkdir(parents=True, exist_ok=True)
    manifest, checksums = [], []
    regions_sha = {"before": [], "after": []}
    for side, table, original in (("backup", backup, regions[1]),
                                   ("main", primary, regions[0])):
        after = table.with_rows(rows)
        changed = (table.rows_offset + offset) // 4096 * 4096
        model = bytearray(original)
        for label, start in (("entry", changed), ("header", table.header_offset)):
            name = f"{side}-{label}"
            manifest.append(f"{name} {table.origin + start // 4096}")
            for version, data in (("before", original), ("after", after)):
                filename = f"{version}-{name}.bin"
                payload = data[start:start + 4096]
                (args.output / filename).write_bytes(payload)
                checksums.append(f"{hashlib.sha256(payload).hexdigest()}  {filename}")
            model[start:start + 4096] = after[start:start + 4096]
        require(model == after, "update changes unexpected sectors")
        require(Table.read(model, 4096, table.origin, table.lba).rows == rows,
                "updated GPT rehearsal failed")
        for version, data in (("before", original), ("after", after)):
            (args.output / f"{version}-{side}.raw").write_bytes(data)
            regions_sha[version].append(f"{hashlib.sha256(data).hexdigest()}  {side}.raw")
    (args.output / "sectors.txt").write_text("\n".join(manifest) + "\n")
    (args.output / "SHA256SUMS").write_text("\n".join(checksums) + "\n")
    for version, entries in regions_sha.items():
        (args.output / f"{version}-regions.sha256").write_text("\n".join(entries) + "\n")
    summary = (f"boot_b attributes {before:016x} -> {before | (1 << 54):016x}\n"
               f"Backup entries CRC before {old_crc:08x}, actual {actual_crc:08x}\n"
               "Rehearsed four sectors. Both resulting GPT CRCs are valid and rows agree.\n")
    (args.output / "plan.txt").write_text(summary)
    print(summary, end="")


if __name__ == "__main__":
    main()
