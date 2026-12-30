# frozen_string_literal: true
# strict: true

require "fileutils"
require "zlib"

module SpinZip
  class StreamState
    attr_accessor :bytes, :crc

    def initialize
      @bytes = 0
      @crc = 0
    end
  end

  class Reader
    DEFAULT_MAX_ENTRIES = 1_000
    DEFAULT_MAX_UNCOMPRESSED_BYTES = 100 * 1024 * 1024
    DEFAULT_MAX_RATIO = 100
    STORED_CHUNK_SIZE = 16_384
    SMALL_BUDGET_BYTES = 262_144
    SMALL_INFLATE_SLICE = 64
    NORMAL_INFLATE_SLICE = 256

    attr_reader :entries

    def initialize(file: nil, buffer: nil, ownership: :buffer, limits: [DEFAULT_MAX_ENTRIES, DEFAULT_MAX_UNCOMPRESSED_BYTES, DEFAULT_MAX_RATIO])
      @file = file
      @buffer = buffer
      @ownership = ownership
      @limits = limits
      @total_size = compute_total_size
      @entries = CentralDirectory.parse(self, @total_size, max_entries).freeze
    end

    def close
      @file.close if @ownership == :owned && @file && !@file.closed?
      nil
    end

    def find_entry(name)
      @entries.each do |entry|
        next unless entry.is_a?(Entry) # strict: allow boxed Array[Entry]
        return entry if entry.name == name
      end
      nil
    end

    alias [] find_entry

    def read(entry_or_name, max_bytes: max_uncompressed_bytes, max_ratio: default_max_ratio)
      out = "".dup.b
      case entry_or_name
      when Entry
        stream_entry(entry_or_name, max_bytes, max_ratio) { |chunk| out << chunk }
      when String
        found = find_entry(entry_or_name)
        raise Error, "entry not found: #{entry_or_name}" unless found.is_a?(Entry)

        stream_entry(found, max_bytes, max_ratio) { |chunk| out << chunk }
      else
        raise ArgumentError, "expected Entry or String"
      end
      out
    end

    def extract_all(dest_dir, max_ratio: default_max_ratio, max_uncompressed_bytes: self.max_uncompressed_bytes)
      raise ArgumentError, "dest_dir must be a String" unless dest_dir.is_a?(String)

      targets = validate_extract_targets(dest_dir)
      FileUtils.mkdir_p(dest_dir)
      remaining = max_uncompressed_bytes
      idx = 0
      while idx < @entries.length
        raw = @entries[idx]
        remaining -= extract_one(raw, targets[idx] || "", remaining, max_ratio) if raw.is_a?(Entry) # strict: allow boxed Array[Entry]
        idx += 1
      end
      dest_dir
    end

    def read_at(offset, length)
      return "".b if length <= 0
      raise FormatError, "unexpected end of ZIP archive" if offset < 0 || offset + length > @total_size

      if @file
        read_file_at(offset, length)
      else
        read_buffer_at(offset, length)
      end
    end

    private

    def max_entries = @limits[0] || DEFAULT_MAX_ENTRIES

    def max_uncompressed_bytes = @limits[1] || DEFAULT_MAX_UNCOMPRESSED_BYTES

    def default_max_ratio = @limits[2] || DEFAULT_MAX_RATIO

    def compute_total_size
      return @file.size if @file
      return @buffer.bytesize if @buffer

      0
    end

    def read_file_at(offset, length)
      return "".b unless @file

      @file.seek(offset)
      data = @file.read(length)
      raise FormatError, "unexpected end of ZIP archive" unless data && data.bytesize == length

      data.b
    end

    def read_buffer_at(offset, length)
      slice = @buffer&.byteslice(offset, length)
      raise FormatError, "unexpected end of ZIP archive" unless slice && slice.bytesize == length

      slice
    end

    def stream_entry(entry, max_bytes, max_ratio, &)
      validate_entry_readable(entry, max_bytes, max_ratio)
      data_offset = locate_entry_data(entry)
      state = StreamState.new
      decompress_entry(entry, data_offset, state, [max_bytes, max_ratio], &)
      verify_integrity(entry, state.bytes, state.crc)
      state.bytes
    end

    def validate_entry_readable(entry, max_bytes, max_ratio)
      raise UnsupportedError, "encrypted ZIP entries are not supported: #{entry.name}" if entry.encrypted?
      unless entry.compression_method == Entry::METHOD_STORED || entry.compression_method == Entry::METHOD_DEFLATE
        raise UnsupportedError, "unsupported compression method #{entry.compression_method} for #{entry.name}"
      end

      check_limits(entry.size, entry.compressed_size, max_bytes, max_ratio)
      return unless entry.compression_method == Entry::METHOD_STORED && entry.compressed_size != entry.size

      raise FormatError, "stored entry size mismatch for #{entry.name}"
    end

    def locate_entry_data(entry)
      header = read_at(entry.local_header_offset, Format::LOCAL_HEADER_SIZE)
      vals = CentralDirectory.unpack_ints(header.unpack(Format::LOCAL_PACK))
      raise FormatError, "invalid local file header signature for #{entry.name}" unless vals[0] == Format::LOCAL_HEADER_SIG

      data_offset = entry.local_header_offset + Format::LOCAL_HEADER_SIZE + (vals[9] || 0) + (vals[10] || 0)
      raise FormatError, "entry data extends past end of archive for #{entry.name}" if data_offset + entry.compressed_size > @total_size

      data_offset
    end

    def decompress_entry(entry, data_offset, state, limits, &)
      max_bytes = limits[0] || 0
      max_ratio = limits[1] || 0
      if entry.compression_method == Entry::METHOD_STORED
        stream_stored(data_offset, entry.compressed_size, max_bytes, state, &)
      else
        stream_deflate(data_offset, entry.compressed_size, [max_bytes, max_ratio], state, &)
      end
      nil
    end

    def stream_stored(offset, length, max_bytes, state)
      pos = 0
      crc = 0
      while pos < length
        chunk_len = [STORED_CHUNK_SIZE, length - pos].min
        chunk = read_at(offset + pos, chunk_len)
        pos += chunk.bytesize
        raise LimitExceededError, "uncompressed size exceeds limit (#{max_bytes} bytes)" if pos > max_bytes

        crc = Zlib.crc32(chunk, crc).to_i # strict: allow Zlib.crc32 returns Integer
        yield chunk
      end
      state.bytes = pos
      state.crc = crc
      nil
    end

    def stream_deflate(offset, comp_size, limits, state, &)
      max_bytes = limits[0] || 0
      max_ratio = limits[1] || 0
      inflater = Zlib::Inflate.new(-Zlib::MAX_WBITS)
      feed_deflate_slices(inflater, [offset, comp_size, max_bytes, max_ratio], state, &)
      tail = inflater.finish.to_s.b
      consume_chunk(tail, comp_size, max_bytes, max_ratio, state, &) unless tail.empty?
      nil
    rescue Zlib::Error
      raise FormatError, "corrupt deflate stream"
    ensure
      inflater.close if inflater && !inflater.closed?
    end

    def feed_deflate_slices(inflater, params, state, &)
      offset = params[0] || 0
      comp_size = params[1] || 0
      max_bytes = params[2] || 0
      max_ratio = params[3] || 0
      slice_size = max_bytes < SMALL_BUDGET_BYTES ? SMALL_INFLATE_SLICE : NORMAL_INFLATE_SLICE
      pos = 0
      while pos < comp_size
        len = [slice_size, comp_size - pos].min
        slice = read_at(offset + pos, len)
        pos += len
        inflater.inflate(slice) { |chunk| consume_chunk(chunk.to_s.b, comp_size, max_bytes, max_ratio, state, &) }
      end
    end

    def consume_chunk(chunk, comp_size, max_bytes, max_ratio, state)
      total_out = state.bytes + chunk.bytesize
      check_limits(total_out, comp_size, max_bytes, max_ratio)
      state.bytes = total_out
      state.crc = Zlib.crc32(chunk, state.crc).to_i # strict: allow Zlib.crc32 returns Integer
      yield chunk
      nil
    end

    def check_limits(uncomp_bytes, comp_size, max_bytes, max_ratio)
      raise LimitExceededError, "uncompressed size exceeds limit (#{max_bytes} bytes)" if uncomp_bytes > max_bytes
      return if max_ratio <= 0 || uncomp_bytes <= 0
      raise FormatError, "invalid compressed size 0 for non-empty entry" if comp_size <= 0
      return if uncomp_bytes <= comp_size * max_ratio

      raise LimitExceededError, "compression ratio exceeds limit (#{max_ratio}:1)"
    end

    def verify_integrity(entry, total_out, crc)
      raise ChecksumError, "size mismatch for #{entry.name} (expected #{entry.size}, got #{total_out})" if total_out != entry.size
      return if crc == entry.crc32

      raise ChecksumError, "CRC-32 mismatch for #{entry.name} (expected #{entry.crc32.to_s(16)}, got #{crc.to_s(16)})"
    end

    def validate_extract_targets(dest_dir)
      @entries.map do |entry|
        raise UnsafePathError, "refusing to extract symlink: #{entry.name}" if entry.symlink?

        PathGuard.safe_extract_path(dest_dir, entry.name)
      end
    end

    def extract_one(entry, target, remaining, max_ratio)
      if entry.directory?
        FileUtils.mkdir_p(target)
        return 0
      end

      FileUtils.mkdir_p(File.dirname(target))
      write_extracted_file(entry, target, remaining, max_ratio)
    end

    def write_extracted_file(entry, target, remaining, max_ratio)
      written = 0
      File.open(target, "wb") do |file|
        written = stream_entry(entry, remaining, max_ratio) { |chunk| file.write(chunk) }
      end
      written
    rescue Error
      FileUtils.rm_f(target)
      raise
    end
  end
end
