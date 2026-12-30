# frozen_string_literal: true
# strict: true

module SpinZip
  class Error < StandardError
  end

  class FormatError < Error
  end

  class ChecksumError < Error
  end

  class UnsafePathError < Error
  end

  class LimitExceededError < Error
  end

  class UnsupportedError < Error
  end
end
