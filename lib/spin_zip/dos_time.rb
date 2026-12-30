# frozen_string_literal: true
# strict: true

module SpinZip
  module DosTime
    MIN_YEAR = 1980
    MAX_YEAR = 2107

    def self.encode(time)
      utc = time.getutc # not utc, which would change the caller's Time
      year = clamp_year(utc.year)
      dos_time = ((utc.hour & 0x1F) << 11) | ((utc.min & 0x3F) << 5) | ((utc.sec / 2) & 0x1F)
      dos_date = (((year - MIN_YEAR) & 0x7F) << 9) | ((utc.month & 0x0F) << 5) | (utc.day & 0x1F)
      [dos_time, dos_date]
    end

    def self.decode(dos_time, dos_date)
      year = ((dos_date >> 9) & 0x7F) + MIN_YEAR
      month = (dos_date >> 5) & 0x0F
      day = dos_date & 0x1F
      hour = (dos_time >> 11) & 0x1F
      minute = (dos_time >> 5) & 0x3F
      second = (dos_time & 0x1F) * 2
      return Time.utc(MIN_YEAR, 1, 1) unless valid_parts?(month, day, hour, minute, second)

      Time.utc(year, month, day, hour, minute, second)
    rescue ArgumentError
      Time.utc(MIN_YEAR, 1, 1)
    end

    def self.clamp_year(year)
      return MIN_YEAR if year < MIN_YEAR
      return MAX_YEAR if year > MAX_YEAR

      year
    end

    def self.valid_parts?(month, day, hour, minute, second)
      month >= 1 && month <= 12 &&
        day >= 1 && day <= 31 &&
        hour <= 23 && minute <= 59 && second <= 59
    end

    private_class_method :clamp_year, :valid_parts?
  end
end
