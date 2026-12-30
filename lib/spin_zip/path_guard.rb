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
      target = File.expand_path("./#{clean}", base) # ./ because a leading ~ would name a home directory
      prefix = base.end_with?("/") ? base : "#{base}/"
      return target if target.start_with?(prefix) || (target == base && entry_name.end_with?("/"))

      raise UnsafePathError, "entry escapes destination directory: #{entry_name}"
    end

    # Refuses a link that is already on the way from dest_dir to target: writing would follow it out.
    def self.refuse_links(dest_dir, target)
      base = File.expand_path(dest_dir)
      current = File.dirname(target)
      while current.bytesize > base.bytesize
        raise UnsafePathError, "refusing to extract through a symlink: #{current}" if File.symlink?(current)

        current = File.dirname(current)
      end
      nil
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
