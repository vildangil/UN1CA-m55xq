#!/usr/bin/env python3
"""Fetch only the target-files zip member from a GitHub Actions artifact.

GitHub Actions artifacts are regular zip archives. Downloading the whole artifact
would include the full flashable ROM zip as well (several GB), so this script uses
HTTP Range requests to read the artifact's central directory, locate the member
containing the target-files zip and stream just that member to disk.
"""

import os
import struct
import sys
import time
import urllib.error
import urllib.request
import zlib
from pathlib import Path

CHUNK_SIZE = 64 * 1024 * 1024
RETRIES = 5


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def log(message):
    print(f"[fetch-artifact] {message}", file=sys.stderr, flush=True)


class RemoteZip:
    def __init__(self, artifact_id):
        repository = os.environ.get("GITHUB_REPOSITORY")
        token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
        if not repository:
            raise RuntimeError("GITHUB_REPOSITORY is not set")
        if not token:
            raise RuntimeError("GH_TOKEN or GITHUB_TOKEN is not set")

        self.api_url = (
            f"https://api.github.com/repos/{repository}/actions/artifacts/{artifact_id}/zip"
        )
        self.token = token
        self.url = self._resolve_url()
        self.total_size = self._get_total_size()
        log(f"Artifact zip size: {self.total_size} bytes")

    def _resolve_url(self):
        request = urllib.request.Request(
            self.api_url,
            headers={
                "Authorization": f"Bearer {self.token}",
                "Accept": "application/vnd.github+json",
                "User-Agent": "unica-ci",
            },
        )
        opener = urllib.request.build_opener(NoRedirect)
        try:
            opener.open(request, timeout=60)
        except urllib.error.HTTPError as error:
            if error.code in (301, 302, 303, 307, 308):
                location = error.headers.get("Location")
                if location:
                    return location
            body = error.read().decode(errors="replace")
            raise RuntimeError(
                f"Failed to resolve artifact {self.api_url}: HTTP {error.code}: {body}"
            )
        raise RuntimeError(f"Expected a redirect while resolving {self.api_url}")

    def _get_total_size(self):
        response = self._open_range(0, 0)
        try:
            content_range = response.headers.get("Content-Range", "")
            if "/" not in content_range:
                raise RuntimeError(
                    f"Server did not return a Content-Range header: {content_range!r}"
                )
            return int(content_range.rsplit("/", 1)[1])
        finally:
            response.close()

    def _open_range(self, start, end):
        request = urllib.request.Request(
            self.url,
            headers={
                "Range": f"bytes={start}-{end}",
                "User-Agent": "unica-ci",
            },
        )
        return urllib.request.urlopen(request, timeout=180)

    def read_range(self, start, end):
        if start < 0 or end < start or end >= self.total_size:
            raise RuntimeError(f"Invalid range: {start}-{end} of {self.total_size}")

        last_error = None
        for attempt in range(1, RETRIES + 1):
            try:
                response = self._open_range(start, end)
                try:
                    status = getattr(response, "status", response.getcode())
                    data = response.read()
                finally:
                    response.close()

                expected = end - start + 1
                if status == 206:
                    if len(data) != expected:
                        raise RuntimeError(
                            f"Short read for range {start}-{end}: {len(data)} != {expected}"
                        )
                    return data
                if status == 200 and start == 0 and end == self.total_size - 1:
                    return data
                raise RuntimeError(f"Unexpected HTTP status {status} for range {start}-{end}")
            except Exception as error:  # noqa: BLE001 - retried below
                last_error = error
                if attempt == RETRIES:
                    break
                log(f"Range {start}-{end} failed (attempt {attempt}/{RETRIES}): {error}")
                time.sleep(2 * attempt)
                try:
                    self.url = self._resolve_url()
                except Exception as refresh_error:  # noqa: BLE001
                    log(f"Failed to refresh artifact URL: {refresh_error}")

        raise RuntimeError(f"Failed to read range {start}-{end}: {last_error}")

    def read_central_directory(self):
        tail_size = min(self.total_size, 65536)
        tail = self.read_range(self.total_size - tail_size, self.total_size - 1)

        eocd_index = tail.rfind(b"PK\x05\x06")
        if eocd_index == -1:
            raise RuntimeError("EOCD record not found in artifact zip")

        eocd = tail[eocd_index : eocd_index + 22]
        if len(eocd) < 22:
            raise RuntimeError("Truncated EOCD record")
        _, _, _, _, entry_count, cd_size, cd_offset = struct.unpack("<IHHHHII", eocd[:20])

        locator_index = tail.rfind(b"PK\x06\x07", 0, eocd_index)
        if locator_index != -1 and (
            entry_count == 0xFFFF or cd_size == 0xFFFFFFFF or cd_offset == 0xFFFFFFFF
        ):
            locator = tail[locator_index : locator_index + 20]
            _, zip64_eocd_offset, _ = struct.unpack("<IQI", locator[4:20])
            zip64_eocd = self.read_range(
                zip64_eocd_offset, min(zip64_eocd_offset + 55, self.total_size - 1)
            )
            if len(zip64_eocd) < 56 or zip64_eocd[:4] != b"PK\x06\x06":
                raise RuntimeError("Invalid ZIP64 EOCD record")
            _, _, _, _, _, _, _, entry_count, cd_size, cd_offset = struct.unpack(
                "<IQHHIIQQQQ", zip64_eocd[:56]
            )

        cd = self.read_range(cd_offset, cd_offset + cd_size - 1)

        entries = []
        position = 0
        while position < len(cd):
            if cd[position : position + 4] != b"PK\x01\x02":
                raise RuntimeError(f"Invalid central directory signature at {position}")
            header = struct.unpack(
                "<IHHHHHHIIIHHHHHII", cd[position : position + 46]
            )
            (
                _,
                _,
                _,
                _,
                compression,
                _,
                _,
                crc32,
                compressed_size,
                uncompressed_size,
                name_len,
                extra_len,
                comment_len,
                _,
                _,
                _,
                local_offset,
            ) = header
            name_start = position + 46
            name = cd[name_start : name_start + name_len].decode(
                "utf-8", errors="replace"
            )

            if (
                compressed_size == 0xFFFFFFFF
                or uncompressed_size == 0xFFFFFFFF
                or local_offset == 0xFFFFFFFF
            ):
                extra_start = name_start + name_len
                extra_end = extra_start + extra_len
                extra_position = extra_start
                while extra_position + 4 <= extra_end:
                    extra_id, extra_size = struct.unpack(
                        "<HH", cd[extra_position : extra_position + 4]
                    )
                    extra_data = cd[
                        extra_position + 4 : extra_position + 4 + extra_size
                    ]
                    if extra_id == 0x0001:
                        data_position = 0
                        if uncompressed_size == 0xFFFFFFFF:
                            uncompressed_size = struct.unpack(
                                "<Q", extra_data[data_position : data_position + 8]
                            )[0]
                            data_position += 8
                        if compressed_size == 0xFFFFFFFF:
                            compressed_size = struct.unpack(
                                "<Q", extra_data[data_position : data_position + 8]
                            )[0]
                            data_position += 8
                        if local_offset == 0xFFFFFFFF:
                            local_offset = struct.unpack(
                                "<Q", extra_data[data_position : data_position + 8]
                            )[0]
                            data_position += 8
                    extra_position += 4 + extra_size

            entries.append(
                {
                    "name": name,
                    "compression": compression,
                    "crc32": crc32,
                    "compressed_size": compressed_size,
                    "uncompressed_size": uncompressed_size,
                    "local_offset": local_offset,
                }
            )
            position += 46 + name_len + extra_len + comment_len

        return entries

    def member_data_offset(self, entry):
        header = self.read_range(entry["local_offset"], entry["local_offset"] + 29)
        if len(header) != 30 or header[:4] != b"PK\x03\x04":
            raise RuntimeError(f"Invalid local header for {entry['name']}")
        _, _, _, method, _, _, _, _, _, name_len, extra_len = struct.unpack(
            "<IHHHHHIIIHH", header
        )
        if method != entry["compression"]:
            raise RuntimeError(f"Compression mismatch for {entry['name']}")
        return entry["local_offset"] + 30 + name_len + extra_len


def extract_member(remote_zip, entry, output_path):
    output_path = Path(output_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    final_path = output_path
    part_path = output_path.with_name(output_path.name + ".part")

    data_offset = remote_zip.member_data_offset(entry)
    compressed_size = entry["compressed_size"]
    uncompressed_size = entry["uncompressed_size"]
    compression = entry["compression"]

    log(
        f"Downloading {entry['name']} "
        f"({compressed_size} compressed / {uncompressed_size} uncompressed bytes)"
    )

    if compression == 0:
        decompressor = None
    elif compression == 8:
        decompressor = zlib.decompressobj(-15)
    else:
        raise RuntimeError(f"Unsupported zip compression method {compression}")

    crc = 0
    written = 0
    processed = 0
    next_log = 1024 * 1024 * 1024

    try:
        with part_path.open("wb") as output:
            while processed < compressed_size:
                chunk_start = data_offset + processed
                chunk_length = min(CHUNK_SIZE, compressed_size - processed)
                chunk = remote_zip.read_range(
                    chunk_start, chunk_start + chunk_length - 1
                )
                processed += len(chunk)

                if decompressor is not None:
                    chunk = decompressor.decompress(chunk)
                if chunk:
                    output.write(chunk)
                    crc = zlib.crc32(chunk, crc)
                    written += len(chunk)

                if processed >= next_log:
                    log(f"Progress: {processed} / {compressed_size} bytes")
                    next_log += 1024 * 1024 * 1024

            if decompressor is not None:
                tail = decompressor.flush()
                if tail:
                    output.write(tail)
                    crc = zlib.crc32(tail, crc)
                    written += len(tail)
                if not decompressor.eof:
                    raise RuntimeError(f"Deflate stream for {entry['name']} is incomplete")

        if written != uncompressed_size:
            raise RuntimeError(
                f"Size mismatch for {entry['name']}: {written} != {uncompressed_size}"
            )
        if (crc & 0xFFFFFFFF) != entry["crc32"]:
            raise RuntimeError(
                f"CRC mismatch for {entry['name']}: "
                f"{crc & 0xFFFFFFFF:08x} != {entry['crc32']:08x}"
            )
        os.replace(part_path, final_path)
    except Exception:
        try:
            part_path.unlink()
        except FileNotFoundError:
            pass
        raise

    log(f"Saved {entry['name']} to {output_path}")


def main():
    if len(sys.argv) != 3:
        print(
            f"Usage: {sys.argv[0]} <artifact-id> <output-target-files.zip>",
            file=sys.stderr,
        )
        return 2

    artifact_id = sys.argv[1]
    output_path = sys.argv[2]

    remote_zip = RemoteZip(artifact_id)
    entries = remote_zip.read_central_directory()
    candidates = [e for e in entries if e["name"].endswith("-target_files.zip")]
    if len(candidates) != 1:
        names = ", ".join(e["name"] for e in entries)
        raise RuntimeError(
            f"Expected exactly one *-target_files.zip in artifact, found {len(candidates)} "
            f"(entries: {names})"
        )

    extract_member(remote_zip, candidates[0], output_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
