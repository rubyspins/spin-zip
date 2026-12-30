require "spin_zip"

def capture_err(klass)
  yield
  "missed"
rescue klass => e
  "#{e.class}:#{e.message}"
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

# Writer: SpinZip.build & SpinZip.write
require "tmpdir"
fixed_time = Time.utc(2026, 7, 15, 14, 32, 46)
built = SpinZip.build do |zip|
  zip.add_directory("docs", mtime: fixed_time)
  zip.add_entry("docs/hello.txt", "hello world " * 20, mtime: fixed_time)
  zip.add_entry("raw.bin", "\x00\x01\x02\xff".b, compression: :stored, mtime: fixed_time)
  zip.add_entry("café.txt", "naïve résumé", mtime: fixed_time)
  zip.add_entry("empty.txt", "", mtime: fixed_time)
end
puts "built_sig=#{built.byteslice(0, 4).unpack1("V").to_s(16)}"
puts "built_bytes=#{built.bytesize}"
puts "built_crc=#{Zlib.crc32(built)}"

Dir.mktmpdir("spin-zip-w-") do |tmp|
  tmp_dir = tmp.to_s
  src = File.join(tmp_dir, "src.txt")
  File.binwrite(src, "from disk payload")
  out = File.join(tmp_dir, "archive.zip")
  returned = SpinZip.write(out) do |zip|
    zip.add_file("imported/src.txt", src, mtime: fixed_time)
  end
  written = File.binread(out)
  puts "write_ok=#{returned == out}:#{written.bytesize}:#{Zlib.crc32(written)}"
end

puts "err_comp=#{capture_err(ArgumentError) { SpinZip.build { |z| z.add_entry("a.txt", "x", compression: :lzma) } }}"
puts "err_write_path=#{capture_err(SpinZip::UnsafePathError) { SpinZip.build { |z| z.add_entry("../escape.txt", "x") } }}"
puts "err_no_block=#{capture_err(ArgumentError) { SpinZip.build }}"
