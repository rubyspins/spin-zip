# frozen_string_literal: true
# strict: true

module SpinZip
  module PathGuard
    def self.validate_entry_name(name)
      raise ArgumentError, "entry name must be a String" unless name.is_a?(String)
      raise UnsafePathError, "entry name must not be empty" if name.empty?

      check_unsafe_characters(name)
      check_unsafe_segments(name)
      name
    end

    def self.safe_extract_path(dest_dir, entry_name)
      validate_entry_name(entry_name)
      base = File.expand_path(dest_dir)
      clean = entry_name.end_with?("/") ? entry_name.byteslice(0, entry_name.bytesize - 1) || "" : entry_name
      target = File.expand_path(clean, base)
      prefix = base.end_with?("/") ? base : "#{base}/"
      raise UnsafePathError, "entry escapes destination directory: #{entry_name}" unless target == base || target.start_with?(prefix)

      target
    end

    def self.check_unsafe_characters(name)
      raise UnsafePathError, "entry name contains NUL byte" if name.include?("\0")
      raise UnsafePathError, "entry name contains backslash: #{name}" if name.include?("\\")
      raise UnsafePathError, "entry name must not be absolute: #{name}" if name.start_with?("/")
      raise UnsafePathError, "entry name contains drive prefix: #{name}" if drive_prefix?(name)
    end

    def self.check_unsafe_segments(name)
      name.split("/").each do |segment|
        raise UnsafePathError, "entry name contains path traversal: #{name}" if segment == ".."
      end
    end

    def self.drive_prefix?(name)
      return false if name.bytesize < 2

      first = name.getbyte(0)
      second = name.getbyte(1)
      return false unless first && second

      ascii_letter?(first) && second == 58
    end

    def self.ascii_letter?(byte) = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)

    private_class_method :check_unsafe_characters, :check_unsafe_segments, :drive_prefix?, :ascii_letter?
  end
end
