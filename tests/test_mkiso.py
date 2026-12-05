#!/usr/bin/env python3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tools import mkiso


def directory_records(data: bytes):
    offset = 0
    while offset < len(data) and data[offset]:
        length = data[offset]
        record = data[offset:offset + length]
        identifier_length = record[32]
        yield (
            int.from_bytes(record[2:6], "little"),
            int.from_bytes(record[10:14], "little"),
            record[25],
            record[33:33 + identifier_length],
        )
        offset += length


def main() -> None:
    disk_image = bytes(range(256)) * 8
    boot_sector = bytearray(512)
    boot_sector[510:512] = b"\x55\xAA"
    iso = mkiso.build_iso(disk_image, bytes(boot_sector))

    assert len(iso) % mkiso.BLOCK_SIZE == 0
    pvd = iso[mkiso.PVD_LBA * mkiso.BLOCK_SIZE:
              (mkiso.PVD_LBA + 1) * mkiso.BLOCK_SIZE]
    assert pvd[:7] == b"\x01CD001\x01"
    assert int.from_bytes(pvd[132:136], "little") == 9

    boot_record = iso[mkiso.BOOT_RECORD_LBA * mkiso.BLOCK_SIZE:
                      (mkiso.BOOT_RECORD_LBA + 1) * mkiso.BLOCK_SIZE]
    assert boot_record[:7] == b"\0CD001\x01"
    assert boot_record[7:30] == b"EL TORITO SPECIFICATION"
    assert boot_record[30:39] == bytes(9)
    assert int.from_bytes(boot_record[71:75], "little") == mkiso.BOOT_CATALOG_LBA

    catalog = iso[mkiso.BOOT_CATALOG_LBA * mkiso.BLOCK_SIZE:
                  (mkiso.BOOT_CATALOG_LBA + 1) * mkiso.BLOCK_SIZE]
    assert catalog[28:30] == b"\xAA\x55"
    assert catalog[30:32] == b"\x55\xAA"
    assert sum(
        int.from_bytes(catalog[offset:offset + 2], "little")
        for offset in range(0, 32, 2)
    ) & 0xFFFF == 0
    assert catalog[32] == 0x88
    assert int.from_bytes(catalog[38:40], "little") == 4
    assert int.from_bytes(catalog[40:44], "little") == mkiso.BOOT_IMAGE_LBA
    assert iso[mkiso.BOOT_IMAGE_LBA * mkiso.BLOCK_SIZE:
               mkiso.BOOT_IMAGE_LBA * mkiso.BLOCK_SIZE + 512] == boot_sector

    root_lba = int.from_bytes(pvd[158:162], "little")
    root = iso[root_lba * mkiso.BLOCK_SIZE:
               (root_lba + 1) * mkiso.BLOCK_SIZE]
    records = list(directory_records(root))
    assert records[2] == (mkiso.BOOT_IMAGE_LBA, mkiso.BLOCK_SIZE,
                          0, b"BOOT.IMG;1")
    assert records[3] == (mkiso.DISK_IMAGE_LBA, len(disk_image),
                          0, b"FOXOS.IMG;1")
    disk_offset = mkiso.DISK_IMAGE_LBA * mkiso.BLOCK_SIZE
    assert iso[disk_offset:disk_offset + len(disk_image)] == disk_image


if __name__ == "__main__":
    main()
