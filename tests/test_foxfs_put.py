#!/usr/bin/env python3
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tools import add_image, foxfs_put, mkfoxfs


def main() -> None:
    table = bytearray(foxfs_put.ENTRY_COUNT * foxfs_put.ENTRY_SIZE)
    bitmap = bytearray(foxfs_put.SECTOR_SIZE)

    deleted = table[:foxfs_put.ENTRY_SIZE]
    deleted[:6] = b"sample"
    deleted[20] = foxfs_put.FILE
    deleted[21:23] = (7).to_bytes(2, "little")
    deleted[23:25] = (2).to_bytes(2, "little")
    deleted[31] = foxfs_put.DELETED_MARKER
    table[:foxfs_put.ENTRY_SIZE] = deleted

    live_offset = foxfs_put.ENTRY_SIZE
    live = bytearray(foxfs_put.ENTRY_SIZE)
    live[:6] = b"sample"
    live[20] = foxfs_put.FILE
    table[live_offset:live_offset + foxfs_put.ENTRY_SIZE] = live

    for sector in range(7, 9):
        foxfs_put.bitmap_set(bitmap, sector, True)

    assert foxfs_put.get_entry(table, 0, b"sample") == 1
    foxfs_put.reclaim_deleted_entries(table, bitmap)
    assert table[:foxfs_put.ENTRY_SIZE] == bytes(foxfs_put.ENTRY_SIZE)
    assert not foxfs_put.bitmap_get(bitmap, 7)
    assert not foxfs_put.bitmap_get(bitmap, 8)
    assert foxfs_put.get_entry(table, 0, b"sample") == 1

    with tempfile.TemporaryDirectory() as temporary_directory:
        temporary = Path(temporary_directory)
        disk_image_path = temporary / "foxos.img"
        disk_image = bytearray(2880 * foxfs_put.SECTOR_SIZE)
        filesystem = mkfoxfs.build_filesystem()
        offset = foxfs_put.HEADER_SECTOR * foxfs_put.SECTOR_SIZE
        disk_image[offset:offset + len(filesystem)] = filesystem
        disk_image_path.write_bytes(disk_image)

        source = temporary / "vacation.png"
        source.write_bytes(b"image-data")
        assert add_image.import_file(disk_image_path, source) == "vacation.png"

        source = temporary / "camera.bmp"
        source.write_bytes(b"bitmap-data")
        assert add_image.import_file(
            disk_image_path, source, "holiday.bmp"
        ) == "holiday.bmp"

        imported = disk_image_path.read_bytes()
        table_offset = (foxfs_put.TABLE_SECTOR * foxfs_put.SECTOR_SIZE)
        table = imported[table_offset:table_offset
                         + foxfs_put.ENTRY_COUNT * foxfs_put.ENTRY_SIZE]
        assert foxfs_put.get_entry(table, 0, b"vacation.png") == 0
        assert foxfs_put.get_entry(table, 0, b"holiday.bmp") == 1
        first = table[:foxfs_put.ENTRY_SIZE]
        first_sector = int.from_bytes(first[21:23], "little")
        data_offset = (
            foxfs_put.DATA_START + first_sector
        ) * foxfs_put.SECTOR_SIZE
        assert imported[data_offset:data_offset + len(b"image-data")] == b"image-data"


if __name__ == "__main__":
    main()
