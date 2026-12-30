# frozen_string_literal: true
# strict: true

module SpinZip
  class Entry
    METHOD_STORED = 0
    METHOD_DEFLATE = 8
    HOST_UNIX = 3
    MODE_MASK = 0o170000
    MODE_DIR = 0o040000
    MODE_SYMLINK = 0o120000

    attr_reader :name, :size, :compressed_size, :crc32, :compression_method, :mtime, :local_header_offset

    def self.pack_header_flags(flags, version_made_by, external_attributes)
      unix_mode = (external_attributes >> 16) & 0xFFFF
      (flags & 0xFFFF) | ((version_made_by & 0xFFFF) << 16) | (unix_mode << 32)
    end

    def initialize(name, metrics, mtime, header_flags)
      @name = name.frozen? ? name : name.dup.freeze
      @size = metrics[0] || 0
      @compressed_size = metrics[1] || 0
      @crc32 = metrics[2] || 0
      @compression_method = metrics[3] || 0
      @local_header_offset = metrics[4] || 0
      @mtime = mtime
      @header_flags = header_flags
    end

    def flags = @header_flags & 0xFFFF

    def version_made_by = (@header_flags >> 16) & 0xFFFF

    def unix_mode = (@header_flags >> 32) & 0xFFFF

    def compression
      return :stored if @compression_method == METHOD_STORED
      return :deflate if @compression_method == METHOD_DEFLATE

      :unknown
    end

    def directory?
      return true if @name.end_with?("/")

      unix_host? && (unix_mode & MODE_MASK) == MODE_DIR
    end

    def symlink? = unix_host? && (unix_mode & MODE_MASK) == MODE_SYMLINK

    def encrypted? = (flags & 0x0001) != 0

    def utf8? = (flags & 0x0800) != 0

    private

    def unix_host? = (version_made_by >> 8) == HOST_UNIX
  end
end
