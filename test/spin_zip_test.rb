require "spin_zip"

puts "version=#{SpinZip::VERSION}"
puts "init_count=#{SpinZip.init_count}"
puts "ascii=#{SpinZip.label("ruby")}"
puts "trimmed=#{SpinZip.label("  spinel  ")}"
puts "unicode=#{SpinZip.label("ルビー ruby")}"
puts "tags=#{SpinZip.join_tags(["ruby", "", "  ", "ルビー", nil, "native"])}"
puts "empty_tags=#{SpinZip.join_tags([])}"

begin
  SpinZip.label("   ")
  puts "blank_error=missed"
rescue ArgumentError => e
  puts "blank_error=#{e.message}"
end

begin
  SpinZip.label(nil)
  puts "nil_error=missed"
rescue ArgumentError => e
  puts "nil_error=#{e.message}"
end
