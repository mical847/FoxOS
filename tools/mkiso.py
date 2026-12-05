#!/usr/bin/env python3
import argparse
from pathlib import Path

BLOCK_SIZE = 2048
PVD_LBA = 16
BOOT_RECORD_LBA = 17
TERMINATOR_LBA = 18
BOOT_CATALOG_LBA = 33
BOOT_IMAGE_LBA = 34
DISK_IMAGE_LBA = 35


def both_endian(value: int, width: int) -> bytes:
    return value.to_bytes(width, "little") + value.to_bytes(width, "big")


def directory_record(
    extent: int, size: int, flags: int, identifier: bytes
) -> bytes:
    identifier_padding = b"\0" if len(identifier) % 2 == 0 else b""
    record_length = 33 + len(identifier) + len(identifier_padding)
    record = bytearray(record_length)
    record[0] = record_length
    record[2:10] = both_endian(extent, 4)
    record[10:18] = both_endian(size, 4)
    record[18:25] = bytes((126, 1, 1, 0, 0, 0, 0))
    record[25] = flags
    record[28:32] = both_endian(1, 2)
    record[32] = len(identifier)
    record[33:33 + len(identifier)] = identifier
    return bytes(record)


def path_table_entry(extent: int) -> bytes:
    return (
        bytes((1, 0))
        + extent.to_bytes(4, "little")
        + (1).to_bytes(2, "little")
        + b"\0"
    )


def volume_descriptor(
    descriptor_type: int, volume_blocks: int, root_lba: int,
    little_path_lba: int, big_path_lba: int
) -> bytes:
    descriptor = bytearray(BLOCK_SIZE)
    descriptor[0] = descriptor_type
    descriptor[1:6] = b"CD001"
    descriptor[6] = 1
    if descriptor_type == 255:
        return bytes(descriptor)

    descriptor[8:40] = b"FOXOS".ljust(32, b" ")
    descriptor[40:72] = b"FOXOS".ljust(32, b" ")
    descriptor[80:88] = both_endian(volume_blocks, 4)
    descriptor[120:124] = both_endian(1, 2)
    descriptor[124:128] = both_endian(1, 2)
    descriptor[128:132] = both_endian(BLOCK_SIZE, 2)
    descriptor[132:140] = both_endian(9, 4)
    descriptor[140:144] = little_path_lba.to_bytes(4, "little")
    descriptor[148:152] = big_path_lba.to_bytes(4, "big")
    descriptor[156:190] = directory_record(
        root_lba, BLOCK_SIZE, 2, b"\0"
    )
    descriptor[881] = 1
    for offset in (813, 830, 847, 864):
        descriptor[offset:offset + 17] = b"2025010100000000\0"
    return bytes(descriptor)


def boot_catalog(boot_image_lba: int) -> bytes:
    catalog = bytearray(BLOCK_SIZE)
    catalog[0] = 1
    catalog[1] = 0
    catalog[30:32] = b"\x55\xAA"
    checksum = (-sum(
        int.from_bytes(catalog[offset:offset + 2], "little")
        for offset in range(0, 32, 2)
    )) & 0xFFFF
    catalog[28:30] = checksum.to_bytes(2, "little")
    catalog[32] = 0x88
    catalog[33] = 0
    catalog[34:36] = b"\0\0"
    catalog[36] = 0
    catalog[38:40] = (4).to_bytes(2, "little")
    catalog[40:44] = boot_image_lba.to_bytes(4, "little")
    return bytes(catalog)


def build_iso(disk_image: bytes, boot_sector: bytes) -> bytes:
    if len(boot_sector) != 512 or boot_sector[510:512] != b"\x55\xAA":
        raise ValueError("boot image must be a 512-byte BIOS boot sector")
    if not disk_image or len(disk_image) % 512:
        raise ValueError("disk image size must be a non-zero multiple of 512")

    disk_blocks = (len(disk_image) + BLOCK_SIZE - 1) // BLOCK_SIZE
    little_path_lba = DISK_IMAGE_LBA + disk_blocks
    big_path_lba = little_path_lba + 1
    root_lba = big_path_lba + 1
    volume_blocks = root_lba + 1
    iso = bytearray(volume_blocks * BLOCK_SIZE)

    iso[PVD_LBA * BLOCK_SIZE:(PVD_LBA + 1) * BLOCK_SIZE] = (
        volume_descriptor(1, volume_blocks, root_lba,
                          little_path_lba, big_path_lba)
    )

    boot_record = bytearray(BLOCK_SIZE)
    boot_record[0:7] = b"\0CD001\x01"
    boot_record[7:39] = b"EL TORITO SPECIFICATION".ljust(32, b"\0")
    boot_record[71:75] = BOOT_CATALOG_LBA.to_bytes(4, "little")
    iso[BOOT_RECORD_LBA * BLOCK_SIZE:
        (BOOT_RECORD_LBA + 1) * BLOCK_SIZE] = boot_record
    iso[TERMINATOR_LBA * BLOCK_SIZE:
        (TERMINATOR_LBA + 1) * BLOCK_SIZE] = volume_descriptor(
            255, volume_blocks, root_lba, little_path_lba, big_path_lba
        )
    iso[BOOT_CATALOG_LBA * BLOCK_SIZE:
        (BOOT_CATALOG_LBA + 1) * BLOCK_SIZE] = boot_catalog(BOOT_IMAGE_LBA)
    iso[BOOT_IMAGE_LBA * BLOCK_SIZE:
        (BOOT_IMAGE_LBA + 1) * BLOCK_SIZE] = (
            boot_sector + bytes(BLOCK_SIZE - len(boot_sector))
        )

    disk_offset = DISK_IMAGE_LBA * BLOCK_SIZE
    iso[disk_offset:disk_offset + len(disk_image)] = disk_image

    little_path = path_table_entry(root_lba)
    big_path = (
        bytes((1, 0))
        + root_lba.to_bytes(4, "big")
        + (1).to_bytes(2, "big")
        + b"\0"
    )
    offset = little_path_lba * BLOCK_SIZE
    iso[offset:offset + len(little_path)] = little_path
    offset = big_path_lba * BLOCK_SIZE
    iso[offset:offset + len(big_path)] = big_path

    root_entries = b"".join((
        directory_record(root_lba, BLOCK_SIZE, 2, b"\0"),
        directory_record(root_lba, BLOCK_SIZE, 2, b"\1"),
        directory_record(BOOT_IMAGE_LBA, BLOCK_SIZE, 0, b"BOOT.IMG;1"),
        directory_record(DISK_IMAGE_LBA, len(disk_image), 0, b"FOXOS.IMG;1"),
    ))
    if len(root_entries) > BLOCK_SIZE:
        raise ValueError("ISO root directory does not fit in one block")
    offset = root_lba * BLOCK_SIZE
    iso[offset:offset + len(root_entries)] = root_entries
    return bytes(iso)


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Build a BIOS-bootable ISO containing the FoxOS disk image"
    )
    parser.add_argument("disk_image", type=Path)
    parser.add_argument("boot_sector", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    try:
        iso = build_iso(args.disk_image.read_bytes(), args.boot_sector.read_bytes())
        args.output.write_bytes(iso)
    except (OSError, ValueError) as error:
        raise SystemExit(f"mkiso: {error}") from error


if __name__ == "__main__":
    main()
