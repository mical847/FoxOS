#!/usr/bin/env python3
import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tools import foxfs_put


def import_file(
    disk_image: Path, source: Path, target: str | None = None
) -> str:
    if not source.is_file():
        foxfs_put.fail(f"{source}: not a regular file")
    try:
        image = bytearray(disk_image.read_bytes())
    except OSError as error:
        foxfs_put.fail(f"{disk_image}: {error}")
    minimum_size = (
        foxfs_put.DATA_START + foxfs_put.DATA_SECTORS
    ) * foxfs_put.SECTOR_SIZE
    if len(image) < minimum_size:
        foxfs_put.fail(f"{disk_image}: disk image is too small")

    destination = target if target is not None else source.name
    foxfs_put.install(image, destination, source)
    try:
        disk_image.write_bytes(image)
    except OSError as error:
        foxfs_put.fail(f"{disk_image}: {error}")
    return destination


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Import a host file into the FoxOS disk image"
    )
    parser.add_argument("disk_image", type=Path)
    parser.add_argument("source", type=Path)
    parser.add_argument(
        "--name", help="FoxOS destination path (defaults to source filename)"
    )
    args = parser.parse_args()

    import_file(args.disk_image, args.source, args.name)


if __name__ == "__main__":
    main()
