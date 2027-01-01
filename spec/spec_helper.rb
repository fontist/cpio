# frozen_string_literal: true

require "cpio"
require "stringio"
require "tempfile"
require "tmpdir"
require "fileutils"

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end
end

module SpecHelpers
  FIXTURES_DIR = File.expand_path("fixtures", __dir__)

  def fixture_path(name)
    File.join(FIXTURES_DIR, name)
  end

  def padding_for(size, alignment)
    (alignment - (size % alignment)) % alignment
  end

  # Build a minimal newc archive from explicit entries for edge-case tests
  # (unsafe names, special files, hardlinks) without going through Writer.
  def build_newc_archive(entries, format: :newc)
    magic = format == :crc ? "070702" : "070701"
    archive = "".b
    entries.each do |entry|
      name = entry.fetch(:name).b + "\0".b
      data = entry.fetch(:data, "").b
      fields = [
        entry.fetch(:ino, 1), entry.fetch(:mode, 0o100644),
        entry.fetch(:uid, 0), entry.fetch(:gid, 0), entry.fetch(:nlink, 1),
        entry.fetch(:mtime, 1_700_000_000), data.bytesize,
        entry.fetch(:dev_major, 0), entry.fetch(:dev_minor, 0),
        entry.fetch(:rdev_major, 0), entry.fetch(:rdev_minor, 0),
        name.bytesize, entry.fetch(:checksum, 0)
      ]
      header = Kernel.format("%s%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x", magic, *fields).b
      archive << header << name
      archive << ("\0".b * padding_for(110 + name.bytesize, 4))
      archive << data
      archive << ("\0".b * padding_for(data.bytesize, 4))
    end
    trailer_name = "TRAILER!!!".b + "\0".b
    fields = [0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, trailer_name.bytesize, 0]
    archive << Kernel.format("%s%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x",
                             magic, *fields).b
    archive << trailer_name
    archive << ("\0".b * padding_for(110 + trailer_name.bytesize, 4))
    archive
  end

  def write_to_tempfile(content, suffix = ".cpio")
    file = Tempfile.new(["cpio-spec", suffix])
    file.binmode
    file.write(content)
    file.close
    yield file.path
  ensure
    file&.unlink
  end
end

RSpec.configure do |config|
  config.include SpecHelpers
end
