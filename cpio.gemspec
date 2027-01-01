# frozen_string_literal: true

lib = File.expand_path("lib", __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require "cpio/version"

Gem::Specification.new do |spec|
  spec.name          = "cpio"
  spec.version       = Cpio::VERSION
  spec.authors       = ["Ribose Inc."]
  spec.email         = ["open.source@ribose.com"]

  spec.summary       = "Pure Ruby CPIO archive reader and writer"
  spec.description   = <<~DESC
    Pure Ruby reader and writer for CPIO archives. Supports the SVR4 newc
    (070701) and CRC (070702) formats and the old portable ASCII (odc,
    070707) and old binary CPIO formats.
  DESC
  spec.homepage      = "https://github.com/fontist/cpio"
  spec.license       = "BSD-2-Clause"
  spec.required_ruby_version = Gem::Requirement.new(">= 2.7.0")

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/fontist/cpio"
  spec.metadata["changelog_uri"] = "https://github.com/fontist/cpio"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.require_paths = ["lib"]
  spec.files         = `git ls-files -z`.split("\x0").reject do |f|
    f.match(%r{^(bin|test|spec|features)/})
  end
  spec.bindir        = "exe"
  spec.executables   = ["rcpio"]

  spec.add_development_dependency "rake", "~> 13.0"
  spec.add_development_dependency "rspec", "~> 3.0"
  spec.add_development_dependency "rubocop", "~> 1.0"
  spec.add_development_dependency "rubocop-performance"
end
