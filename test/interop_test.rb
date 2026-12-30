require "fileutils"
require "open3"
require "tmpdir"
require "spin_zip"

def run_tool(*cmd, chdir:)
  out, err, status = Open3.capture3(*cmd, chdir:)
  raise "#{cmd.join(" ")} failed (exit #{status.exitstatus}):\n#{out}\n#{err}" unless status.success?

  out
end

Dir.mktmpdir("spin-zip-interop-") do |tmp|
  fixed_time = Time.utc(2026, 7, 15, 14, 32, 46)
  binary_data = (0..255).to_a.pack("C*") * 8
  text_data = "Ruby Spins ZIP interoperability test\n" * 50

  # 1. Archive created by SpinZip -> verified and extracted by system `unzip`
  large_src = File.join(tmp, "large_src.txt")
  large_data = (0...1000).map { |idx| "interop-#{idx}:val-#{(idx * 7919) % 10_000}\n" }.join.b
  File.binwrite(large_src, large_data)

  spin_zip_path = File.join(tmp, "from_spin.zip")
  SpinZip.write(spin_zip_path) do |zip|
    zip.add_directory("nested/sub", mtime: fixed_time)
    zip.add_entry("nested/sub/text.txt", text_data, mtime: fixed_time)
    zip.add_entry("binary.dat", binary_data, compression: :stored, mtime: fixed_time)
    zip.add_file("streamed/large.txt", large_src, mtime: fixed_time)
    zip.add_entry("café.txt", "naïve résumé", mtime: fixed_time)
    zip.add_entry("empty.txt", "", mtime: fixed_time)
  end

  run_tool("unzip", "-t", spin_zip_path, chdir: tmp)
  unzip_dir = File.join(tmp, "unzipped")
  FileUtils.mkdir_p(unzip_dir)
  run_tool("unzip", "-q", spin_zip_path, "-d", unzip_dir, chdir: tmp)

  raise "text mismatch" unless File.binread(File.join(unzip_dir, "nested/sub/text.txt")) == text_data.b
  raise "binary mismatch" unless File.binread(File.join(unzip_dir, "binary.dat")) == binary_data
  raise "streamed large mismatch" unless File.binread(File.join(unzip_dir, "streamed/large.txt")) == large_data
  raise "utf8 mismatch" unless File.binread(File.join(unzip_dir, "café.txt")) == "naïve résumé".b
  raise "empty mismatch" unless File.binread(File.join(unzip_dir, "empty.txt")) == "".b

  # 2. Archive created by system `zip` -> read and extracted by SpinZip
  src_dir = File.join(tmp, "src")
  FileUtils.mkdir_p(File.join(src_dir, "dir/deep"))
  File.binwrite(File.join(src_dir, "dir/deep/note.txt"), text_data)
  File.binwrite(File.join(src_dir, "raw.bin"), binary_data)
  File.binwrite(File.join(src_dir, "empty.txt"), "")

  sys_zip_path = File.join(tmp, "from_sys.zip")
  run_tool("zip", "-q", "-r", sys_zip_path, "dir", "raw.bin", "empty.txt", chdir: src_dir)

  SpinZip.open(sys_zip_path) do |zip|
    raise "note mismatch" unless zip.read("dir/deep/note.txt") == text_data.b
    raise "raw mismatch" unless zip.read("raw.bin") == binary_data
    raise "empty mismatch" unless zip.read("empty.txt") == "".b

    out_dir = File.join(tmp, "spin_extracted")
    zip.extract_all(out_dir)
    raise "extracted note mismatch" unless File.binread(File.join(out_dir, "dir/deep/note.txt")) == text_data.b
    raise "extracted raw mismatch" unless File.binread(File.join(out_dir, "raw.bin")) == binary_data
  end

  # 3. Streamed system `zip` (with data descriptors, bit 3 set) -> read by SpinZip
  stream_zip_path = File.join(tmp, "streamed.zip")
  stream_bytes, err, st = Open3.capture3("zip", "-q", "-", "raw.bin", "dir/deep/note.txt", chdir: src_dir)
  raise "zip stream failed: #{err}" unless st.success?

  File.binwrite(stream_zip_path, stream_bytes)
  SpinZip.open(stream_zip_path) do |zip|
    raise "streamed raw mismatch" unless zip.read("raw.bin") == binary_data
    raise "streamed note mismatch" unless zip.read("dir/deep/note.txt") == text_data.b
  end
end

puts "interop=ok"
