# frozen_string_literal: true
# strict: true

require "fileutils"

module SpinZip
  # Writes a file beside its target and moves it there once it is whole. A failure leaves what
  # was there before, and a link at the target is replaced, not followed.
  module PartFile
    MODE = File::WRONLY | File::CREAT | File::EXCL | File::BINARY
    @count = 0
    @lock = Mutex.new

    def self.replace(target)
      part = "#{target}.#{Process.pid}-#{next_number}.part"
      begin
        File.open(part, MODE) { |file| yield file }
        File.rename(part, target)
      ensure
        FileUtils.rm_f(part) # gone already if it was moved
      end
      nil
    end

    def self.next_number = @lock.synchronize { @count += 1 }
    private_class_method :next_number
  end
end
