# frozen_string_literal: true
# strict: true

require "stringio"
require_relative "spin_zip/version"
require_relative "spin_zip/errors"
require_relative "spin_zip/format"
require_relative "spin_zip/dos_time"
require_relative "spin_zip/path_guard"
require_relative "spin_zip/entry"
require_relative "spin_zip/writer"

module SpinZip
  def self.write(path)
    raise ArgumentError, "SpinZip.write requires a block" unless block_given?
    raise ArgumentError, "path must be a String" unless path.is_a?(String)

    File.open(path, "wb") do |file|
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
end
