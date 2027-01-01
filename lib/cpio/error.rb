# frozen_string_literal: true

module Cpio
  # Base error class for all CPIO errors.
  class Error < StandardError; end

  # Raised when an archive's magic does not match a known CPIO format.
  class UnknownFormatError < Error; end

  # Raised when an archive ends before a complete header, name, and data are read.
  class TruncatedArchiveError < Error; end

  # Raised when an archive header is malformed or fails consistency checks.
  class InvalidArchiveError < Error; end

  # Raised when a CRC-format entry's data checksum does not match its header.
  class ChecksumError < Error; end

  # Raised when a value cannot be represented in the selected legacy format.
  class UnsupportedFeatureError < Error; end

  # Raised when an entry name would escape the extraction directory or
  # traverse a symlink created from the archive.
  class UnsafePathError < Error; end
end
