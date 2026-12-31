# Changelog

## 0.1.1

- The gem's files have no `# frozen_string_literal: true`: run Ruby with `--enable-frozen-string-literal` to freeze string literals, as Spinel does.

## 0.1.0

First release.

- Standard PKWARE ZIP writer (`SpinZip.write`, `SpinZip.build`, `SpinZip::Writer`) supporting `DEFLATE` and `STORED` entries, directories, chunk-streamed `add_file`, UTF-8 filenames (bit 11), DOS timestamps, and CRC-32.
- Bounded ZIP reader (`SpinZip.open`, `SpinZip.open_buffer`, `SpinZip::Reader`, `SpinZip::Entry`) supporting file paths, `File` handles, `StringIO`, and in-memory binary `String` buffers, `read` / `read_stream`, and archives with data descriptors.
- Built-in security hardening: path traversal / absolute / drive / backslash / NUL / duplicate & case-collision rejection, refusal of symlink entries and of links in the destination on `extract_all`, files replaced only once complete, `max_entries`, `max_uncompressed_bytes`, and streaming `max_ratio` decompression-bomb limits.
- Clear `SpinZip::UnsupportedError` for encrypted entries, multi-disk archives, ZIP64, and unsupported compression methods.
