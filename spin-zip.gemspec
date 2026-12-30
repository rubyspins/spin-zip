require_relative "lib/spin_zip/version"

Gem::Specification.new do |spec|
  spec.name = "spin-zip"
  spec.version = SpinZip::VERSION
  spec.authors = ["Ruby Spins contributors"]
  spec.summary = "Safe ZIP reading and writing on CRuby and Spinel"
  spec.description = "A CRuby and Spinel replacement for rubyzip and zip_kit using only Ruby's standard library: " \
                     "bounded streaming ZIP reader and writer with built-in zip-slip, symlink, and zip-bomb protection."
  spec.license = "MIT"
  spec.homepage = "https://github.com/rubyspins/spin-zip"
  spec.metadata = {
    "changelog_uri" => "https://github.com/rubyspins/spin-zip/blob/main/CHANGELOG.md",
    "source_code_uri" => "https://github.com/rubyspins/spin-zip",
    "rubygems_mfa_required" => "true"
  }
  spec.required_ruby_version = ">= 3.4"

  # Explicit file list works before the first git commit and ships both require spellings.
  spec.files = [
    "CHANGELOG.md",
    "LICENSE",
    "README.md",
    "spin.toml",
    "spin-zip.rb",
    "spin_zip.rb",
    *Dir.glob("lib/**/*.rb", base: __dir__).sort,
    *Dir.glob("sig/**/*.rbs", base: __dir__).sort
  ].uniq
  spec.require_paths = ["lib"]
  # rbs -I sig validate checks the signatures in sig/ (bin/verify runs it).
  spec.add_development_dependency "rbs", ">= 3.4", "< 5"
end
