# frozen_string_literal: true
# strict: true

module SpinZip
  module CentralDirectory
    def self.parse(reader, total_size, max_entries)
      raise FormatError, "truncated ZIP archive" if total_size < Format::EOCD_MIN_SIZE

      eocd_offset = locate_eocd(reader, total_size).to_i
      check_zip64_locator(reader, eocd_offset)
      parse_eocd_and_entries(reader, eocd_offset, max_entries)
    end

    def self.locate_eocd(reader, total_size)
      max_tail = Format::EOCD_MIN_SIZE + Format::MAX_COMMENT_SIZE
      tail_len = total_size < max_tail ? total_size : max_tail
      tail_start = total_size - tail_len
      tail = reader.read_slice(tail_start, tail_len)
      search_pos = tail_len - Format::EOCD_MIN_SIZE

      while search_pos >= 0
        found = tail.rindex(Format::EOCD_SIG_BYTES, search_pos)
        break unless found.is_a?(Integer)

        comment_len = tail.byteslice(found + 20, 2)&.unpack1("v").to_i # strict: allow unpack1 returns Integer
        return tail_start + found if found + Format::EOCD_MIN_SIZE + comment_len == tail_len

        search_pos = found - 1
      end

      raise FormatError, "end of central directory signature not found"
    end

    def self.check_zip64_locator(reader, eocd_offset)
      return if eocd_offset < 20
      return unless reader.read_slice(eocd_offset - 20, 4) == Format::ZIP64_LOCATOR_SIG_BYTES

      raise UnsupportedError, "ZIP64 archives are not supported"
    end

    def self.parse_eocd_and_entries(reader, eocd_offset, max_entries)
      vals = unpack_ints(reader.read_slice(eocd_offset, Format::EOCD_MIN_SIZE).unpack(Format::EOCD_PACK))
      disk_num = int_at(vals, 1)
      cd_disk = int_at(vals, 2)
      disk_entries = int_at(vals, 3)
      total_entries = int_at(vals, 4)
      cd_size = int_at(vals, 5)
      cd_offset = int_at(vals, 6)
      validate_eocd(disk_num, cd_disk, disk_entries, total_entries, max_entries)
      validate_bounds(total_entries, cd_size, cd_offset, eocd_offset)
      parse_entries(reader.read_slice(cd_offset, cd_size), total_entries)
    end

    def self.validate_eocd(disk_num, cd_disk, disk_entries, total_entries, max_entries)
      raise UnsupportedError, "multi-disk ZIP archives are not supported" if disk_num != 0 || cd_disk != 0 || disk_entries != total_entries
      raise UnsupportedError, "ZIP64 archives are not supported" if total_entries == Format::MAX_U16
      raise LimitExceededError, "archive has #{total_entries} entries (max #{max_entries})" if total_entries > max_entries
    end

    def self.validate_bounds(total_entries, cd_size, cd_offset, eocd_offset)
      raise UnsupportedError, "ZIP64 archives are not supported" if cd_size == Format::MAX_U32 || cd_offset == Format::MAX_U32
      return if cd_offset + cd_size <= eocd_offset && total_entries >= 0

      raise FormatError, "central directory extends past end of archive"
    end

    def self.parse_entries(cd_bytes, total_entries)
      entries = []
      cursor = [0]
      total_entries.times do
        entries << parse_one(cd_bytes, cursor)
      end
      entries
    end

    def self.parse_one(cd_bytes, cursor)
      pos = cursor[0] || 0
      raise FormatError, "truncated central directory header" if pos + Format::CENTRAL_HEADER_SIZE > cd_bytes.bytesize

      raw_header = cd_bytes.byteslice(pos, Format::CENTRAL_HEADER_SIZE) || "".b
      vals = unpack_ints(raw_header.unpack(Format::CENTRAL_PACK))
      raise FormatError, "invalid central directory signature" unless vals[0] == Format::CENTRAL_HEADER_SIG

      check_entry_zip64(int_at(vals, 8), int_at(vals, 9), int_at(vals, 16))
      name = extract_name(cd_bytes, pos + Format::CENTRAL_HEADER_SIZE, vals, cursor)
      build_entry(name, vals)
    end

    def self.check_entry_zip64(comp_size, uncomp_size, local_offset)
      return unless comp_size == Format::MAX_U32 || uncomp_size == Format::MAX_U32 || local_offset == Format::MAX_U32

      raise UnsupportedError, "ZIP64 entries are not supported"
    end

    def self.extract_name(cd_bytes, name_start, vals, cursor)
      name_len = int_at(vals, 10)
      extra_len = int_at(vals, 11)
      comment_len = int_at(vals, 12)
      next_pos = name_start + name_len + extra_len + comment_len
      raise FormatError, "truncated central directory entry" if next_pos > cd_bytes.bytesize

      cursor[0] = next_pos
      raw_name = cd_bytes.byteslice(name_start, name_len) || "".b
      decode_name(raw_name, int_at(vals, 3))
    end

    def self.decode_name(raw_name, flags)
      utf8 = raw_name.dup.force_encoding(Encoding::UTF_8)
      return utf8 if utf8.valid_encoding?
      raise FormatError, "invalid UTF-8 entry name" unless (flags & Format::FLAG_UTF8) == 0

      raw_name
    end

    def self.build_entry(name, vals)
      metrics = [int_at(vals, 9), int_at(vals, 8), int_at(vals, 7), int_at(vals, 4), int_at(vals, 16)]
      mtime = DosTime.decode(int_at(vals, 5), int_at(vals, 6))
      header_flags = Entry.pack_header_flags(int_at(vals, 3), int_at(vals, 1), int_at(vals, 15))
      Entry.new(name, metrics, mtime, header_flags)
    end

    def self.unpack_ints(fields)
      fields.map(&:to_i) # strict: allow unpack returns Integer
    end

    def self.int_at(vals, idx) = vals[idx] || 0

    private_class_method :locate_eocd, :check_zip64_locator, :parse_eocd_and_entries, :validate_eocd, :validate_bounds,
      :parse_entries, :parse_one, :check_entry_zip64, :extract_name, :decode_name,
      :build_entry, :int_at
  end
end
