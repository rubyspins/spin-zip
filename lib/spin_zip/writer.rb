# frozen_string_literal: true
# strict: true

require "zlib"

module SpinZip
  class Writer
    def initialize(file = nil)
      @file = file
      @buffer = file.nil? ? "".dup.b : nil
      @offset = 0
      @records = []
      @finished = false
    end

    def bytes = @buffer || "".b

    def add_entry(name, data, compression: :deflate, mtime: Time.now.utc)
      ensure_open
      raise ArgumentError, "entry data must be a String" unless data.is_a?(String)
      raise ArgumentError, "mtime must be a Time" unless mtime.is_a?(Time)

      valid_name = PathGuard.validate_entry_name(name)
      method = resolve_compression(compression)
      write_record(valid_name, data.b, method, mtime, Format::EXT_ATTR_FILE)
      self
    end

    def add_directory(name, mtime: Time.now.utc)
      ensure_open
      raise ArgumentError, "directory name must be a String" unless name.is_a?(String)
      raise ArgumentError, "mtime must be a Time" unless mtime.is_a?(Time)

      dir_name = name.end_with?("/") ? name : "#{name}/"
      valid_name = PathGuard.validate_entry_name(dir_name)
      write_record(valid_name, "".b, Entry::METHOD_STORED, mtime, Format::EXT_ATTR_DIR)
      self
    end

    def add_file(name, source_path, compression: :deflate, mtime: read_file_mtime(source_path))
      raise ArgumentError, "source_path must be a String" unless source_path.is_a?(String)

      data = File.binread(source_path)
      add_entry(name, data, compression:, mtime:)
    end

    def finish
      return @offset if @finished

      cd_offset = @offset
      check_u32(cd_offset, "central directory offset exceeds 32-bit ZIP limit")
      @records.each { |record| write_bytes(record) }
      cd_size = @offset - cd_offset
      check_u32(cd_size, "central directory size exceeds 32-bit ZIP limit")
      write_eocd(@records.length, cd_size, cd_offset)
      @finished = true
      @offset
    end

    private

    def ensure_open
      raise Error, "ZIP writer is already finished" if @finished
      raise UnsupportedError, "ZIP archive exceeds 65535 entries (ZIP64 unsupported)" if @records.length >= Format::MAX_U16
    end

    def resolve_compression(compression)
      return Entry::METHOD_DEFLATE if compression == :deflate
      return Entry::METHOD_STORED if compression == :stored

      raise ArgumentError, "unsupported compression: #{compression.inspect} (expected :deflate or :stored)"
    end

    def read_file_mtime(source_path)
      raise ArgumentError, "source_path must be a String" unless source_path.is_a?(String)

      mtime = File.mtime(source_path)
      Time.at(mtime.to_i).utc # strict: allow File.mtime returns Time
    end

    def write_record(name, raw, method, mtime, ext_attr)
      name_bytes = name.b
      raise UnsupportedError, "entry name exceeds 65535 bytes" if name_bytes.bytesize > Format::MAX_U16

      payload = method == Entry::METHOD_DEFLATE ? raw_deflate(raw) : raw
      crc = Zlib.crc32(raw).to_i # strict: allow Zlib.crc32 returns Integer
      dos_time, dos_date = DosTime.encode(mtime)
      header_offset = @offset
      check_entry_limits(raw.bytesize, payload.bytesize, header_offset)

      write_local_header(name_bytes, payload, [method, dos_time || 0, dos_date || 0, crc, raw.bytesize])
      @records << build_central_header(
        name_bytes,
        [method, dos_time || 0, dos_date || 0, crc, payload.bytesize, raw.bytesize, ext_attr, header_offset]
      )
    end

    def check_entry_limits(raw_size, comp_size, header_offset)
      check_u32(raw_size, "entry uncompressed size exceeds 32-bit ZIP limit (ZIP64 unsupported)")
      check_u32(comp_size, "entry compressed size exceeds 32-bit ZIP limit (ZIP64 unsupported)")
      check_u32(header_offset, "archive offset exceeds 32-bit ZIP limit (ZIP64 unsupported)")
    end

    def check_u32(value, message)
      raise UnsupportedError, message if value >= Format::MAX_U32
    end

    def write_local_header(name_bytes, payload, fields)
      header = [
        Format::LOCAL_HEADER_SIG, Format::VERSION_NEEDED, Format::FLAG_UTF8,
        fields[0], fields[1], fields[2], fields[3], payload.bytesize, fields[4],
        name_bytes.bytesize, 0
      ].pack(Format::LOCAL_PACK)
      write_bytes(header)
      write_bytes(name_bytes)
      write_bytes(payload)
    end

    def build_central_header(name_bytes, fields)
      header = [
        Format::CENTRAL_HEADER_SIG, Format::VERSION_MADE_BY_UNIX, Format::VERSION_NEEDED,
        Format::FLAG_UTF8, fields[0], fields[1], fields[2], fields[3], fields[4], fields[5],
        name_bytes.bytesize, 0, 0, 0, 0, fields[6], fields[7]
      ].pack(Format::CENTRAL_PACK)
      header + name_bytes
    end

    def write_eocd(count, cd_size, cd_offset)
      eocd = [Format::EOCD_SIG, 0, 0, count, count, cd_size, cd_offset, 0].pack(Format::EOCD_PACK)
      write_bytes(eocd)
    end

    def raw_deflate(raw)
      deflater = Zlib::Deflate.new(Zlib::DEFAULT_COMPRESSION, -Zlib::MAX_WBITS)
      deflater.deflate(raw, Zlib::FINISH).to_s.b
    ensure
      deflater.close if deflater && !deflater.closed?
    end

    def write_bytes(bytes)
      if @file
        @file.write(bytes)
      elsif @buffer
        @buffer << bytes
      end
      @offset += bytes.bytesize
    end
  end
end
