# SpinZip

Read and write ZIP archives with built-in zip-slip and zip-bomb protection — a CRuby and [Spinel](https://github.com/rubyspins/spinel) replacement for `rubyzip` and `zip_kit` using only Ruby's standard library (`zlib`, `stringio`, `fileutils`).

```ruby
# Gemfile: gem "spin-zip"
require "spin_zip"

# Write to a file
SpinZip.write("export.zip") do |zip|
  zip.add_entry("manifest.json", '{"version":1}')
  zip.add_file("docs/readme.txt", "/path/to/readme.txt")
  zip.add_entry("raw.bin", bytes, compression: :stored)
  zip.add_directory("assets")
end

# Build in memory
archive = SpinZip.build do |zip|
  zip.add_entry("hello.txt", "world")
end

# Read from a file, File handle, StringIO, or in-memory String
SpinZip.open("export.zip", max_entries: 1_000, max_uncompressed_bytes: 100 * 1024 * 1024) do |zip|
  zip.entries.each do |entry|
    entry.name             # => "manifest.json"
    entry.size             # uncompressed byte size
    entry.compressed_size
    entry.crc32
    entry.directory?
    content = zip.read(entry)
  end
  zip.read_stream("manifest.json") { |chunk| process(chunk) }
  zip.extract_all("dest/", max_ratio: 100)
end

SpinZip.open_buffer(archive) { |zip| zip.read("hello.txt") } # => "world"
```

## Security defaults

- **Zip-slip & collision rejection:** rejects path traversal (`..`), absolute paths (`/etc/passwd`), Windows drive prefixes (`C:`), backslashes, NUL bytes, and duplicate or case-colliding paths (`README.txt` vs `readme.txt`) before `extract_all` writes to disk (`SpinZip::UnsafePathError`).
- **Links:** `extract_all` refuses symlink entries, and refuses to write through a link that is already in the destination (`SpinZip::UnsafePathError`). Don't let someone else change the destination while it runs.
- **Whole files only:** `extract_all` and `SpinZip.write` replace a file once the new one is complete and checked, so a failure leaves the old one. `extract_all` replaces files of the same name, and files extracted before a failure stay.
- **Bounded streaming I/O:** `add_file` streams source files in 16 KiB chunks without buffering full files; `read_stream` and `extract_all` stream decompression while enforcing `max_entries` (default `1_000`), `max_uncompressed_bytes` (default `100 MiB`, per-entry on `read`/`read_stream` and cumulative on `extract_all`), and `max_ratio` (default `100:1`, for entries over 1 MiB) so spoofed-header zip bombs fail before allocating full memory (`SpinZip::LimitExceededError`).
- **Integrity verification:** checks that both headers name the same file, CRC-32, and uncompressed byte counts (`SpinZip::FormatError`, `SpinZip::ChecksumError`).

`read` returns bytes: call `force_encoding("UTF-8")` on text. The writer refuses a name it already has.

## Scope

In 0.1.0: PKWARE ZIP reading and writing (`STORED` and `DEFLATE`), UTF-8 filenames (flag bit 11), DOS timestamps (kept in UTC), file and in-memory buffer APIs, bounded streaming extraction, and system `zip`/`unzip` interoperability.

Left out: ZipCrypto/AES encryption, multi-disk spanning, ZIP64 >4 GiB archives (raises `SpinZip::UnsupportedError`), and in-place archive modification.

## Verify

```sh
bundle install
./bin/verify --index
./bin/lint
./bin/strict
```

## License

MIT — see [LICENSE](LICENSE).
