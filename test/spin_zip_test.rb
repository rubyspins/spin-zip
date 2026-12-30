require "fileutils"
require "stringio"
require "tmpdir"
require "zlib"
require "spin_zip"

def capture_err(klass)
  yield
  "missed"
rescue klass => e
  "#{e.class}:#{e.message}"
end

def raw_zip(entries_spec, eocd_overrides: {})
  body = "".dup.b
  cd = "".dup.b
  entries_spec.each do |spec|
    name_b = spec[:name].b
    payload = spec[:payload].b
    method = spec[:method] || 0
    flags = spec[:flags] || 0x0800
    crc = spec[:crc] || Zlib.crc32(payload)
    uncomp_size = spec[:size] || payload.bytesize
    comp_size = spec[:comp_size] || payload.bytesize
    ext_attr = spec[:ext_attr] || (0o100644 << 16)
    offset = body.bytesize

    local = [0x04034b50, 20, flags, method, 0, 0x21, crc, comp_size, uncomp_size, name_b.bytesize, 0].pack("VvvvvvVVVvv")
    body << local << name_b << payload

    central = [
      0x02014b50, (3 << 8) | 20, 20, flags, method, 0, 0x21, crc, comp_size, uncomp_size,
      name_b.bytesize, 0, 0, 0, 0, ext_attr, offset
    ].pack("VvvvvvvVVVvvvvvVV")
    cd << central << name_b
  end

  cd_offset = body.bytesize
  count = eocd_overrides[:total_entries] || entries_spec.length
  disk_num = eocd_overrides[:disk_num] || 0
  cd_size = eocd_overrides[:cd_size] || cd.bytesize
  eocd = [0x06054b50, disk_num, 0, count, count, cd_size, cd_offset, 0].pack("VvvvvVVv")
  body << cd << eocd
end

puts "version=#{SpinZip::VERSION}"

# DosTime round-trip and clamping
t = Time.utc(2026, 7, 15, 14, 32, 46)
dos_t, dos_d = SpinZip::DosTime.encode(t)
decoded = SpinZip::DosTime.decode(dos_t, dos_d)
puts "dos_roundtrip=#{decoded.strftime("%Y-%m-%dT%H:%M:%SZ")}"
puts "dos_zero=#{SpinZip::DosTime.decode(0, 0).strftime("%Y-%m-%dT%H:%M:%SZ")}"
early_t, early_d = SpinZip::DosTime.encode(Time.utc(1970, 5, 1, 0, 0, 0))
puts "dos_clamp=#{SpinZip::DosTime.decode(early_t, early_d).strftime("%Y-%m-%d")}"

# PathGuard safe & unsafe paths
puts "path_ok=#{SpinZip::PathGuard.validate_entry_name("docs/café.txt")}"
puts "path_extract=#{SpinZip::PathGuard.safe_extract_path("/tmp/dest", "docs/readme.txt").end_with?("/dest/docs/readme.txt")}"
puts "path_traversal=#{capture_err(SpinZip::UnsafePathError) { SpinZip::PathGuard.validate_entry_name("../evil.txt") }}"
puts "path_nested_traversal=#{capture_err(SpinZip::UnsafePathError) { SpinZip::PathGuard.validate_entry_name("a/../../evil.txt") }}"
puts "path_abs=#{capture_err(SpinZip::UnsafePathError) { SpinZip::PathGuard.validate_entry_name("/etc/passwd") }}"
puts "path_drive=#{capture_err(SpinZip::UnsafePathError) { SpinZip::PathGuard.validate_entry_name("C:/evil.txt") }}"
puts "path_backslash=#{capture_err(SpinZip::UnsafePathError) { SpinZip::PathGuard.validate_entry_name('a\\b.txt') }}"
puts "path_nul=#{capture_err(SpinZip::UnsafePathError) { SpinZip::PathGuard.validate_entry_name("a\0b.txt") }}"
puts "path_empty=#{capture_err(SpinZip::UnsafePathError) { SpinZip::PathGuard.validate_entry_name("") }}"

# Entry predicates
file_flags = SpinZip::Entry.pack_header_flags(0x0800, (3 << 8) | 20, 0o100644 << 16)
entry = SpinZip::Entry.new("hello.txt", [12, 10, 0x12345678, 8, 0], t, file_flags)
puts "entry=#{entry.name}:#{entry.size}:#{entry.compressed_size}:#{entry.compression}:#{entry.directory?}:#{entry.symlink?}:#{entry.encrypted?}:#{entry.utf8?}"

link_flags = SpinZip::Entry.pack_header_flags(0x0800, (3 << 8) | 20, 0o120777 << 16)
link = SpinZip::Entry.new("link", [4, 4, 0, 0, 0], t, link_flags)
puts "symlink=#{link.symlink?}:#{link.directory?}:#{link.compression}"

dir_flags = SpinZip::Entry.pack_header_flags(0x0801, (3 << 8) | 20, 0o040755 << 16)
dir = SpinZip::Entry.new("sub/", [0, 0, 0, 0, 0], t, dir_flags)
puts "dir=#{dir.directory?}:#{dir.symlink?}:#{dir.encrypted?}"

# Round-trip build + open_buffer + StringIO
fixed_time = Time.utc(2026, 7, 15, 14, 32, 46)
binary_payload = (0..255).to_a.pack("C*")
hello_payload = "hello world " * 20
utf8_payload = "naïve résumé 日本語"

built = SpinZip.build do |zip|
  zip.add_directory("docs", mtime: fixed_time)
  zip.add_entry("docs/hello.txt", hello_payload, mtime: fixed_time)
  zip.add_entry("raw.bin", binary_payload, compression: :stored, mtime: fixed_time)
  zip.add_entry("日本語/café.txt", utf8_payload, mtime: fixed_time)
  zip.add_entry("empty.txt", "", mtime: fixed_time)
end
puts "built_bytes=#{built.bytesize}:crc=#{Zlib.crc32(built)}"

SpinZip.open_buffer(built) do |zip|
  names = zip.entries.map(&:name).join(",")
  puts "read_names=#{names}"
  e_hello = zip["docs/hello.txt"]
  e_raw = zip.find_entry("raw.bin")
  e_utf8 = zip["日本語/café.txt"]
  e_empty = zip["empty.txt"]
  e_dir = zip["docs/"]
  puts "rt_hello=#{zip.read(e_hello) == hello_payload.b}:comp=#{e_hello.compression}:mtime=#{e_hello.mtime.strftime("%Y-%m-%dT%H:%M:%SZ")}"
  puts "rt_raw=#{zip.read("raw.bin") == binary_payload}:comp=#{e_raw.compression}:crc=#{e_raw.crc32 == Zlib.crc32(binary_payload)}"
  puts "rt_utf8=#{zip.read(e_utf8) == utf8_payload.b}:utf8=#{e_utf8.utf8?}"
  puts "rt_empty=#{zip.read(e_empty).bytesize}:dir=#{e_dir.directory?}"
  streamed = "".dup.b
  chunks = 0
  total = zip.read_stream(e_hello) do |chunk|
    streamed << chunk
    chunks += 1
  end
  puts "rt_stream=#{streamed == hello_payload.b}:total=#{total}:chunks_gt0=#{chunks > 0}"
  puts "err_stream_block=#{capture_err(ArgumentError) { zip.read_stream("docs/hello.txt") }}"
end

SpinZip.open(StringIO.new(built)) do |zip|
  puts "sio_read=#{zip.read("empty.txt").bytesize}:count=#{zip.entries.length}"
end

# Write to file, open from path & File handle, extract_all
tmp_dir = Dir.mktmpdir("spin-zip-rt-").to_s
begin
  src = "#{tmp_dir}/src.txt"
  File.binwrite(src, "from disk payload")
  large_payload = (0...1200).map { |idx| "row-#{idx}:chunk-#{(idx * 7919) % 10_000}\n" }.join.b
  large_src = "#{tmp_dir}/large.txt"
  File.binwrite(large_src, large_payload)
  empty_src = "#{tmp_dir}/empty.txt"
  File.binwrite(empty_src, "")
  zip_path = "#{tmp_dir}/archive.zip"
  returned = SpinZip.write(zip_path) do |zip|
    zip.add_file("imported/src.txt", src, mtime: fixed_time)
    zip.add_file("imported/large_deflate.txt", large_src, mtime: fixed_time)
    zip.add_file("imported/large_stored.txt", large_src, compression: :stored, mtime: fixed_time)
    zip.add_file("imported/empty.txt", empty_src, mtime: fixed_time)
    zip.add_entry("nested/a.txt", "alpha", compression: :stored, mtime: fixed_time)
  end
  written = File.binread(zip_path)
  puts "write_ok=#{returned == zip_path}:#{written.bytesize}:#{Zlib.crc32(written)}"

  # Also test streaming add_file into in-memory SpinZip.build
  built_from_file = SpinZip.build do |zip|
    zip.add_file("mem/large.txt", large_src, mtime: fixed_time)
    zip.add_file("mem/stored.txt", src, compression: :stored, mtime: fixed_time)
  end
  SpinZip.open_buffer(built_from_file) do |zip|
    puts "build_add_file=#{zip.read("mem/large.txt") == large_payload}:#{zip.read("mem/stored.txt") == "from disk payload".b}"
  end

  # Blockless open + close
  reader = SpinZip.open(zip_path)
  puts "blockless_read=#{reader.read("imported/src.txt")}"
  puts "streamed_large=#{reader.read("imported/large_deflate.txt") == large_payload}:#{reader.read("imported/large_stored.txt") == large_payload}:#{reader.read("imported/empty.txt").bytesize}"
  reader.close

  # Open from File handle + extract_all
  dest = "#{tmp_dir}/extracted"
  File.open(zip_path, "rb") do |file|
    SpinZip.open(file) do |zip|
      zip.extract_all(dest)
    end
  end
  puts "extracted_src=#{File.binread("#{dest}/imported/src.txt")}"
  puts "extracted_nested=#{File.binread("#{dest}/nested/a.txt")}"

  # Security: path traversal & symlink rejected BEFORE touching disk
  trav_zip = raw_zip([{ name: "../evil.txt", payload: "pwn" }])
  trav_dest = "#{tmp_dir}/trav_dest"
  puts "sec_traversal=#{capture_err(SpinZip::UnsafePathError) { SpinZip.open_buffer(trav_zip) { |z| z.extract_all(trav_dest) } }}"
  puts "sec_traversal_clean=#{!File.exist?("#{tmp_dir}/evil.txt")}"

  abs_zip = raw_zip([{ name: "/etc/passwd", payload: "pwn" }])
  puts "sec_abs=#{capture_err(SpinZip::UnsafePathError) { SpinZip.open_buffer(abs_zip) { |z| z.extract_all(trav_dest) } }}"

  symlink_zip = raw_zip([{ name: "bad_link", payload: "/etc/passwd", ext_attr: 0o120777 << 16 }])
  puts "sec_symlink=#{capture_err(SpinZip::UnsafePathError) { SpinZip.open_buffer(symlink_zip) { |z| z.extract_all(trav_dest) } }}"

  dup_zip = raw_zip([{ name: "a.txt", payload: "first" }, { name: "a.txt", payload: "second" }])
  puts "sec_dup=#{capture_err(SpinZip::UnsafePathError) { SpinZip.open_buffer(dup_zip) { |z| z.extract_all(trav_dest) } }}"

  case_zip = raw_zip([{ name: "README.txt", payload: "upper" }, { name: "readme.txt", payload: "lower" }])
  puts "sec_case=#{capture_err(SpinZip::UnsafePathError) { SpinZip.open_buffer(case_zip) { |z| z.extract_all(trav_dest) } }}"

  # Security: cumulative max_uncompressed_bytes on extract_all
  multi_zip = SpinZip.build do |z|
    z.add_entry("a.txt", "a" * 60, compression: :stored, mtime: fixed_time)
    z.add_entry("b.txt", "b" * 60, compression: :stored, mtime: fixed_time)
  end
  lim_dest = "#{tmp_dir}/lim_dest"
  puts "sec_cum_bytes=#{capture_err(SpinZip::LimitExceededError) { SpinZip.open_buffer(multi_zip, max_uncompressed_bytes: 100) { |z| z.extract_all(lim_dest) } }}"

  # A link that is already in dest: nothing is written through it
  outside = "#{tmp_dir}/outside"
  linked = "#{tmp_dir}/linked"
  FileUtils.mkdir_p([outside, linked])
  File.binwrite("#{outside}/keep.txt", "mine")
  File.symlink(outside, "#{linked}/docs")
  File.symlink("#{outside}/keep.txt", "#{linked}/keep.txt")
  through = SpinZip.build { |z| z.add_entry("docs/x.txt", "pwn", mtime: fixed_time) }
  refused = capture_err(SpinZip::UnsafePathError) { SpinZip.open_buffer(through) { |z| z.extract_all(linked) } }
  puts "link_dir=#{refused.include?("through a symlink")}:#{!File.exist?("#{outside}/x.txt")}"
  SpinZip.open_buffer(SpinZip.build { |z| z.add_entry("keep.txt", "new", mtime: fixed_time) }) { |z| z.extract_all(linked) }
  puts "link_file=#{File.binread("#{outside}/keep.txt")}:#{File.binread("#{linked}/keep.txt")}"

  # A failure leaves the files that were there
  damaged = SpinZip.build { |z| z.add_entry("src.txt", "hello", compression: :stored, mtime: fixed_time) }.sub("hello", "hellO")
  puts "keep_extracted=#{capture_err(SpinZip::ChecksumError) { SpinZip.open_buffer(damaged) { |z| z.extract_all(tmp_dir) } }.start_with?("SpinZip::ChecksumError")}:#{File.binread(src)}"
  puts "keep_archive=#{capture_err(ArgumentError) { SpinZip.write(zip_path) { |_z| raise ArgumentError, "mine" } }}:#{File.binread(zip_path) == written}"
  puts "no_parts=#{Dir.children(tmp_dir).none? { |name| name.end_with?(".part") }}"

  # Names: ~ is a letter like any other, and a path can't be a file and a directory
  tilde = "#{tmp_dir}/tilde"
  SpinZip.open_buffer(SpinZip.build { |z| z.add_entry("~$report.docx", "x", mtime: fixed_time) }) { |z| z.extract_all(tilde) }
  puts "tilde=#{Dir.children(tilde).join(",")}"
  both = SpinZip.build { |z| z.add_entry("a", "1", mtime: fixed_time).add_entry("a/b", "2", mtime: fixed_time) }
  puts "file_and_dir=#{capture_err(SpinZip::UnsafePathError) { SpinZip.open_buffer(both) { |z| z.extract_all(tilde) } }.include?("both a file and a directory")}"
ensure
  FileUtils.rm_rf(tmp_dir)
end

# Security: corrupt CRC-32, truncated archive, bad deflate
bad_crc_zip = raw_zip([{ name: "a.txt", payload: "hello", crc: 0xdeadbeef }])
puts "sec_crc=#{capture_err(SpinZip::ChecksumError) { SpinZip.open_buffer(bad_crc_zip) { |z| z.read("a.txt") } }}"
puts "sec_trunc=#{capture_err(SpinZip::FormatError) { SpinZip.open_buffer("PK\x03\x04short".b) }}"

bad_deflate_zip = raw_zip([{ name: "bad.bin", payload: "not-valid-deflate-bytes", method: 8, size: 10 }])
puts "sec_deflate=#{capture_err(SpinZip::FormatError) { SpinZip.open_buffer(bad_deflate_zip) { |z| z.read("bad.bin") } }}"

# Security: max_entries, max_uncompressed_bytes, high-ratio zip bomb, spoofed-header zip bomb
three_entries = SpinZip.build do |z|
  z.add_entry("1.txt", "1", mtime: fixed_time)
  z.add_entry("2.txt", "2", mtime: fixed_time)
  z.add_entry("3.txt", "3", mtime: fixed_time)
end
puts "sec_max_entries=#{capture_err(SpinZip::LimitExceededError) { SpinZip.open_buffer(three_entries, max_entries: 2) }}"

big_stored = SpinZip.build { |z| z.add_entry("big.txt", "x" * 500, compression: :stored, mtime: fixed_time) }
puts "sec_max_bytes=#{capture_err(SpinZip::LimitExceededError) { SpinZip.open_buffer(big_stored, max_uncompressed_bytes: 200) { |z| z.read("big.txt") } }}"

bomb_raw = "\0" * (2 * 1024 * 1024)
bomb_zip = SpinZip.build { |z| z.add_entry("bomb.bin", bomb_raw, mtime: fixed_time) }
puts "sec_bomb_ratio=#{capture_err(SpinZip::LimitExceededError) { SpinZip.open_buffer(bomb_zip) { |z| z.read("bomb.bin") } }}"

# Spoofed header bomb: header lies and claims size = 100, but stream expands to 2 MiB
deflater = Zlib::Deflate.new(Zlib::BEST_COMPRESSION, -Zlib::MAX_WBITS)
bomb_deflated = deflater.deflate(bomb_raw, Zlib::FINISH)
deflater.close
spoof_bomb_zip = raw_zip([{ name: "spoof.bin", payload: bomb_deflated, method: 8, size: 100, crc: 0 }])
puts "sec_spoof_bomb=#{capture_err(SpinZip::LimitExceededError) { SpinZip.open_buffer(spoof_bomb_zip, max_uncompressed_bytes: 50_000, max_ratio: 100) { |z| z.read("spoof.bin") } }}"

# Unsupported features: encrypted, multi-disk, ZIP64, unknown compression method
enc_zip = raw_zip([{ name: "secret.txt", payload: "abc", flags: 0x0801 }])
puts "unsup_enc=#{capture_err(SpinZip::UnsupportedError) { SpinZip.open_buffer(enc_zip) { |z| z.read("secret.txt") } }}"

md_zip = raw_zip([{ name: "a.txt", payload: "a" }], eocd_overrides: { disk_num: 1 })
puts "unsup_multidisk=#{capture_err(SpinZip::UnsupportedError) { SpinZip.open_buffer(md_zip) }}"

z64_zip = raw_zip([{ name: "a.txt", payload: "a" }], eocd_overrides: { total_entries: 0xFFFF })
puts "unsup_zip64=#{capture_err(SpinZip::UnsupportedError) { SpinZip.open_buffer(z64_zip) }}"

bzip_zip = raw_zip([{ name: "a.txt", payload: "a", method: 12 }])
puts "unsup_method=#{capture_err(SpinZip::UnsupportedError) { SpinZip.open_buffer(bzip_zip) { |z| z.read("a.txt") } }}"

# Writer argument guards
puts "err_comp=#{capture_err(ArgumentError) { SpinZip.build { |z| z.add_entry("a.txt", "x", compression: :lzma) } }}"
puts "err_write_path=#{capture_err(SpinZip::UnsafePathError) { SpinZip.build { |z| z.add_entry("../escape.txt", "x") } }}"
puts "err_no_block=#{capture_err(ArgumentError) { SpinZip.build }}"
puts "err_duplicate=#{capture_err(ArgumentError) { SpinZip.build { |z| z.add_entry("a.txt", "1").add_entry("a.txt", "2") } }}"
puts "err_name_bytes=#{capture_err(ArgumentError) { SpinZip.build { |z| z.add_entry("\x83\x65.txt".b, "x") } }}"

# The caller's Time stays as it is, and blank text is no bomb
local = Time.new(2026, 7, 15, 9, 0, 0, "+09:00")
blank = SpinZip.build { |z| z.add_entry("blank.txt", " " * 20_000, mtime: local) }
puts "mtime_kept=#{local.utc_offset}:blank=#{SpinZip.open_buffer(blank) { |z| z.read("blank.txt").bytesize }}"

# The local header has to name the same file
renamed = SpinZip.build { |z| z.add_entry("safe.txt", "x", mtime: fixed_time) }.sub("safe.txt", "evil.txt")
puts "sec_local_name=#{capture_err(SpinZip::FormatError) { SpinZip.open_buffer(renamed) { |z| z.read("safe.txt") } }}"
