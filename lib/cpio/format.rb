# frozen_string_literal: true

module Cpio
  # Format metadata and magic detection for the four CPIO formats this gem
  # reads and writes:
  #
  # * +:newc+ — SVR4 portable ASCII format without CRC (magic "070701")
  # * +:crc+  — SVR4 portable ASCII format with byte-sum checksum ("070702")
  # * +:odc+  — old portable ASCII format (magic "070707")
  # * +:bin+  — old binary format (16-bit magic octal 070707, either byte order)
  module Format
    SUPPORTED_FORMATS = %i[newc crc odc bin].freeze

    MAGIC = {
      newc: "070701",
      crc: "070702",
      odc: "070707"
    }.freeze

    BINARY_MAGIC = 0o070707

    ALIASES = {
      binary: :bin,
      old_binary: :bin,
      old_bin: :bin,
      portable: :odc,
      old_ascii: :odc,
      new_ascii: :newc
    }.freeze

    HEADER_SIZES = {
      newc: 110,
      crc: 110,
      odc: 76,
      bin: 26
    }.freeze

    NAMES = {
      newc: "CPIO newc (SVR4)",
      crc: "CPIO newc with CRC (SVR4)",
      odc: "CPIO ODC (portable ASCII)",
      bin: "CPIO binary (old)"
    }.freeze

    module_function

    # Normalize a format name, raising ArgumentError for unsupported formats.
    def normalize(format)
      raise ArgumentError, "CPIO format must be given" if format.nil?

      symbol = format.to_sym
      symbol = ALIASES.fetch(symbol, symbol)
      unless SUPPORTED_FORMATS.include?(symbol)
        raise ArgumentError,
              "unsupported CPIO format: #{format.inspect} " \
              "(expected one of #{SUPPORTED_FORMATS.join(", ")})"
      end
      symbol
    end

    def magic_for(format)
      symbol = normalize(format)
      symbol == :bin ? BINARY_MAGIC : MAGIC.fetch(symbol)
    end

    # Detect the format from the first bytes of an archive.
    #
    # @param bytes [String] at least the first 6 bytes of the archive
    # @return [Symbol, nil]
    def detect(bytes)
      return nil if bytes.nil?

      data = bytes.to_s.b
      return nil if data.bytesize < 2

      if data.bytesize >= 6
        magic = data.byteslice(0, 6)
        MAGIC.each do |format, value|
          return format if magic == value
        end
      end

      word = data.byteslice(0, 2)
      return :bin if word.unpack1("v") == BINARY_MAGIC || word.unpack1("n") == BINARY_MAGIC

      nil
    end

    def format_name(format)
      NAMES.fetch(normalize(format))
    end
  end
end
