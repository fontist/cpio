# frozen_string_literal: true

# Top-level namespace for the pure-Ruby CPIO archive library.
#
# @example Read an archive
#   Cpio.list("archive.cpio").each { |entry| puts entry.name }
#
# @example Extract an archive
#   Cpio.extract("archive.cpio", "output/")
#
# @example Create an archive
#   Cpio.create("archive.cpio", format: :newc) do |writer|
#     writer.add_file("hello.txt")
#     writer.add_directory("dir")
#   end
module Cpio
  autoload :VERSION, "cpio/version"
  autoload :Error, "cpio/error"
  autoload :UnknownFormatError, "cpio/error"
  autoload :TruncatedArchiveError, "cpio/error"
  autoload :InvalidArchiveError, "cpio/error"
  autoload :ChecksumError, "cpio/error"
  autoload :UnsupportedFeatureError, "cpio/error"
  autoload :UnsafePathError, "cpio/error"
  autoload :Constants, "cpio/constants"
  autoload :Format, "cpio/format"
  autoload :Entry, "cpio/entry"
  autoload :Reader, "cpio/reader"
  autoload :Writer, "cpio/writer"
  autoload :CLI, "cpio/cli"

  class << self
    # Create a CPIO archive at +path+ (or write to an IO destination).
    #
    # Yields a {Writer} for adding entries, then writes the archive with the
    # trailer and block padding.
    #
    # @param path [String, Pathname, IO] destination
    # @param format [Symbol] :newc, :crc, :odc, or :bin
    # @return [String, Pathname, IO] the destination
    def create(path, format: :newc)
      writer = Writer.new(path, format: format)
      yield writer if block_given?
      writer.write
    end

    # Open and parse a CPIO archive.
    #
    # With a block, yields the {Reader} and returns the block's value;
    # without a block, returns the open {Reader}.
    #
    # @param path [String, Pathname, IO] archive source
    # @param options [Hash] reader options (+format:+, +verify_checksums:+)
    # @return [Reader] (or the block's value when a block is given)
    def open(path, **options)
      reader = Reader.new(path, **options).open
      return reader unless block_given?

      begin
        yield reader
      ensure
        reader.close
      end
    end

    # Return all entries (excluding the trailer) of an archive.
    #
    # @return [Array<Entry>]
    def list(path, **options)
      reader = Reader.new(path, **options).open
      begin
        reader.entries
      ensure
        reader.close
      end
    end

    # Extract all entries of an archive into +output_dir+.
    #
    # @return [String] +output_dir+
    def extract(path, output_dir, **options)
      reader = Reader.new(path, **options).open
      begin
        reader.extract_all(output_dir)
      ensure
        reader.close
      end
    end
  end
end
