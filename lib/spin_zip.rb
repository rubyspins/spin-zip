# frozen_string_literal: true
# strict: true

require "stringio"
require_relative "spin_zip/version"
require_relative "spin_zip/errors"
require_relative "spin_zip/format"
require_relative "spin_zip/dos_time"
require_relative "spin_zip/path_guard"
require_relative "spin_zip/part_file"
require_relative "spin_zip/entry"
require_relative "spin_zip/writer"
require_relative "spin_zip/central_directory"
require_relative "spin_zip/reader"

module SpinZip
  def self.write(path)
    raise ArgumentError, "SpinZip.write requires a block" unless block_given?
    raise ArgumentError, "path must be a String" unless path.is_a?(String)

    PartFile.replace(path) do |file|
      writer = Writer.new(file)
      yield writer
      writer.finish
    end
    path
  end

  def self.build
    raise ArgumentError, "SpinZip.build requires a block" unless block_given?

    writer = Writer.new
    yield writer
    writer.finish
    writer.bytes
  end

  def self.open(
    source,
    max_entries: Reader::DEFAULT_MAX_ENTRIES,
    max_uncompressed_bytes: Reader::DEFAULT_MAX_UNCOMPRESSED_BYTES,
    max_ratio: Reader::DEFAULT_MAX_RATIO
  )
    limits = validate_limits(max_entries, max_uncompressed_bytes, max_ratio)
    reader = open_source(source, limits)
    return reader unless block_given?

    begin
      yield reader
    ensure
      reader.close
    end
  end

  def self.open_source(source, limits)
    return open_path(source, limits) if source.is_a?(String)
    return Reader.new(file: source, ownership: :borrowed, limits:) if source.is_a?(File)
    return Reader.new(buffer: source.string.to_s.b, ownership: :buffer, limits:) if source.is_a?(StringIO) # strict: allow StringIO#string

    raise ArgumentError, "source must be a file path String, File, or StringIO"
  end

  def self.open_path(path, limits)
    file = File.open(path, "rb") # rubocop:disable Style/FileOpen -- the reader closes it
    Reader.new(file:, ownership: :owned, limits:)
  rescue StandardError
    file&.close
    raise
  end

  def self.open_buffer(
    bytes,
    max_entries: Reader::DEFAULT_MAX_ENTRIES,
    max_uncompressed_bytes: Reader::DEFAULT_MAX_UNCOMPRESSED_BYTES,
    max_ratio: Reader::DEFAULT_MAX_RATIO
  )
    raise ArgumentError, "bytes must be a String" unless bytes.is_a?(String)

    limits = validate_limits(max_entries, max_uncompressed_bytes, max_ratio)
    reader = Reader.new(buffer: bytes.b, ownership: :buffer, limits:)
    return reader unless block_given?

    yield reader
  end

  def self.validate_limits(max_entries, max_uncompressed_bytes, max_ratio)
    raise ArgumentError, "max_entries must be a non-negative Integer" unless max_entries.is_a?(Integer) && max_entries >= 0
    unless max_uncompressed_bytes.is_a?(Integer) && max_uncompressed_bytes >= 0
      raise ArgumentError, "max_uncompressed_bytes must be a non-negative Integer"
    end
    raise ArgumentError, "max_ratio must be a non-negative Integer" unless max_ratio.is_a?(Integer) && max_ratio >= 0

    [max_entries, max_uncompressed_bytes, max_ratio]
  end

  private_class_method :validate_limits, :open_source, :open_path
end
