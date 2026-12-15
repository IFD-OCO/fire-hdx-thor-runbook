"""Compare the derived Mjölnir system image to the pinned ZIP, read-only."""

import argparse
import hashlib
from pathlib import Path
import struct
import sys
from zipfile import BadZipFile, ZipFile
import zlib


ZIP_BYTES = 1619807555
ZIP_SHA256 = "5c208516a82aece24e0fb84ce0e0db67480fb04b95ab7815470d7b6e49e8d6c3"
RAW_BYTES = 3758096384
RAW_MD5 = "d57925a0acebc804c06174bf33a5f8ae"
SPARSE_HEADER = struct.Struct("<I4H4I")
CHUNK_HEADER = struct.Struct("<2H2I")
SPARSE_MAGIC = 0xED26FF3A
RAW, FILL, DONT_CARE, CRC32 = 0xCAC1, 0xCAC2, 0xCAC3, 0xCAC4
BUFFER_SIZE = 1 << 20


def read_exact(stream, count):
    data = stream.read(count)
    if len(data) != count:
        raise ValueError("truncated image")
    return data


def expand(sparse, expected_size):
    """Yield bounded buffers of the logical bytes encoded by Android sparse v1."""
    header = SPARSE_HEADER.unpack(read_exact(sparse, SPARSE_HEADER.size))
    magic, major, minor, file_header, chunk_header, block, blocks, chunks, checksum = header
    if (magic != SPARSE_MAGIC or (major, minor) != (1, 0)
            or file_header < SPARSE_HEADER.size or chunk_header < CHUNK_HEADER.size
            or block == 0 or block % 4 or blocks * block != expected_size
            or chunks == 0):
        raise ValueError("unexpected sparse header or expanded size")
    read_exact(sparse, file_header - SPARSE_HEADER.size)
    remaining = expected_size
    crc = 0
    for _ in range(chunks):
        kind, _, chunk_blocks, total_size = CHUNK_HEADER.unpack(
            read_exact(sparse, CHUNK_HEADER.size)
        )
        read_exact(sparse, chunk_header - CHUNK_HEADER.size)
        size = chunk_blocks * block
        payload_size = total_size - chunk_header
        if kind == CRC32:
            if size != 0 or payload_size != 4:
                raise ValueError("invalid sparse CRC32 chunk")
            if struct.unpack("<I", read_exact(sparse, 4))[0] != crc:
                raise ValueError("sparse CRC32 checkpoint mismatch")
            continue
        if not 0 < size <= remaining:
            raise ValueError("invalid sparse chunk span")
        remaining -= size
        if kind == RAW and payload_size == size:
            pattern = None
        elif kind == FILL and payload_size == 4:
            pattern = read_exact(sparse, 4) * (BUFFER_SIZE // 4)
        elif kind == DONT_CARE and payload_size == 0:
            pattern = bytes(BUFFER_SIZE)
        else:
            raise ValueError("unrecognized sparse chunk or invalid payload length")
        while size:
            count = min(BUFFER_SIZE, size)
            data = read_exact(sparse, count) if pattern is None else pattern[:count]
            crc = zlib.crc32(data, crc)
            yield data
            size -= count
    if remaining or sparse.read(1):
        raise ValueError("sparse size mismatch or trailing data")
    if checksum and checksum != crc:
        raise ValueError("sparse image checksum mismatch")


def verify(work):
    zip_path = work / "Mjolnir-1.0-thor.zip"
    raw_path = work / "system_raw.img"
    with zip_path.open("rb") as archive_file, raw_path.open("rb") as raw:
        archive_file.seek(0, 2)
        if archive_file.tell() != ZIP_BYTES:
            raise ValueError("wrong Mjölnir ZIP length")
        archive_file.seek(0)
        zip_sha256 = hashlib.sha256()
        for data in iter(lambda: archive_file.read(BUFFER_SIZE), b""):
            zip_sha256.update(data)
        if zip_sha256.hexdigest() != ZIP_SHA256:
            raise ValueError("wrong Mjölnir ZIP SHA-256")
        with ZipFile(archive_file) as archive:
            system = [item for item in archive.infolist() if item.filename == "system.img"]
            if len(system) != 1:
                raise ValueError("need exactly one root-level system.img in the pinned ZIP")
            with archive.open(system[0]) as sparse:
                raw_md5 = hashlib.md5(usedforsecurity=False)
                raw_sha256 = hashlib.sha256()
                offset = 0
                for expected in expand(sparse, RAW_BYTES):
                    actual = read_exact(raw, len(expected))
                    if expected != actual:
                        raise ValueError(f"raw bytes differ in block starting at byte {offset}")
                    raw_md5.update(actual)
                    raw_sha256.update(actual)
                    offset += len(actual)
                if raw.read(1) or raw_md5.hexdigest() != RAW_MD5:
                    raise ValueError("wrong raw system length or historical MD5")
    return raw_sha256.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    args = parser.parse_args()
    try:
        print(f"SYSTEM_RAW_OK sha256={verify(args.work)}")
    except (OSError, ValueError, BadZipFile, RuntimeError, zlib.error) as error:
        print(f"STOP: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
