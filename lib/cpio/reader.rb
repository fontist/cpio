# frozen_string_literal: true

require "fileutils"

module Cpio
  # Reader for CPIO archives in the newc, crc, odc, and old binary formats.
  #
  # The format is detected from the archive magic. All entries are parsed
  # (including the trailer, which is not exposed in {#entries}), and CRC
  # checksums are verified by default for crc-format archives.
  class Reader
    include Constants

    attr_reader :source, :format, :entries

    class << self
      # Open a reader and optionally yield it, closing it afterwards.
      def open(source, **options)
        reader = new(source, **options).open
        return reader unless block_given?

        begin
          yield reader
        ensure
          reader.close
        end
      end
    end

    def initialize(source, format: nil, verify_checksums: true)
      @source = source
      @requested_format = format.nil? ? nil : Format.normalize(format)
      @verify_checksums = verify_checksums
      @entries = []
      @format = nil
      @endianness = nil
      @opened = false
    end

    # Parse the archive. Returns self.
    def open
      return self if @opened

      if @source.respond_to?(:read)
        parse_stream(@source)
      else
        File.open(@source.to_s, "rb") { |io| parse_stream(io) }
      end
      @opened = true
      self
    end

    def close
      @opened = false
    end

    # Alias for {#entries} (kept for callers that expect a listing method).
    def list
      @entries
    end

    def each(&block)
      return enum_for(:each) unless block

      @entries.each(&block)
    end

    def format_name
      Format.format_name(@format)
    end

    # Extract a single entry, looked up by its archive name, to +output_path+.
    def extract_entry(entry_name, output_path)
      entry = @entries.find { |candidate| candidate.name == entry_name }
      raise Errno::ENOENT, "entry not found: #{entry_name.inspect}" unless entry

      donors = hardlink_donors
      extract_to(entry, output_path, data_for(entry, donors))
      output_path
    end

    # Extract every entry into +output_dir+.
    #
    # Entry names are confined to +output_dir+; names containing ".." or
    # paths that traverse an existing symlink raise {UnsafePathError}. Device
    # nodes, FIFOs, and sockets are skipped with a warning.
    def extract_all(output_dir)
      FileUtils.mkdir_p(output_dir)
      root = File.expand_path(output_dir)
      donors = hardlink_donors
      directories = []

      @entries.each do |entry|
        target = extraction_target(root, entry.name)
        next if target.nil?
        next if skip_extraction?(entry)

        if entry.directory?
          FileUtils.mkdir_p(target)
          directories << [entry, target]
        elsif entry.symlink?
          extract_symlink(entry, target, data_for(entry, donors))
        else
          extract_file(entry, target, data_for(entry, donors))
        end
      end

      directories.sort_by { |(_entry, path)| -path.length }.each do |entry, path|
        apply_metadata(entry, path)
      end

      output_dir
    end

    private

    def parse_stream(io)
      @entries = []
      prefix = read_exact(io, 6, "archive magic")
      detected = Format.detect(prefix)
      raise UnknownFormatError, "not a CPIO archive (magic: #{prefix.inspect})" if detected.nil?

      if @requested_format && @requested_format != detected
        raise InvalidArchiveError,
              "archive magic is #{detected.inspect}, expected #{@requested_format.inspect}"
      end

      @format = detected
      @endianness = detect_binary_endianness(prefix) if @format == :bin

      loop do
        entry = parse_entry(io, prefix)
        prefix = nil
        if entry.trailer?
          @trailer = entry
          break
        end
        @entries << entry
      end
    end

    def parse_entry(io, prefix)
      case @format
      when :newc, :crc then parse_newc(io, prefix)
      when :odc then parse_odc(io, prefix)
      when :bin then parse_binary(io, prefix)
      else
        raise UnknownFormatError, "unsupported CPIO format: #{@format.inspect}"
      end
    end

    def detect_binary_endianness(prefix)
      word_le = prefix.byteslice(0, 2).unpack1("v")
      word_be = prefix.byteslice(0, 2).unpack1("n")
      return :little if word_le == Format::BINARY_MAGIC
      return :big if word_be == Format::BINARY_MAGIC

      raise UnknownFormatError, "invalid binary CPIO magic"
    end

    def read_header(io, prefix, size, label)
      if prefix
        prefix + read_exact(io, size - prefix.bytesize, "#{label} header")
      else
        read_exact(io, size, "#{label} header")
      end
    end

    def parse_newc(io, prefix)
      header = read_header(io, prefix, Format::HEADER_SIZES[:newc], "newc")
      magic = Format::MAGIC.fetch(@format)
      body = header.byteslice(6, 104)
      unless header.byteslice(0, 6) == magic && body.match?(/\A[0-9a-fA-F]{104}\z/)
        raise InvalidArchiveError, "malformed #{@format} CPIO header"
      end

      values = []
      13.times do |index|
        values << body.byteslice(index * 8, 8).to_i(16)
      end
      ino, mode, uid, gid, nlink, mtime, filesize, dev_major, dev_minor,
        rdev_major, rdev_minor, namesize, checksum = values

      name = read_name(io, namesize)
      skip_padding(io, 110 + namesize, 4)
      data = read_data(io, filesize)
      skip_padding(io, filesize, 4)

      verify_checksum!(name, data, checksum) if @format == :crc && @verify_checksums

      Entry.new(
        format: @format, ino: ino, mode: mode, uid: uid, gid: gid,
        nlink: nlink, mtime: mtime, filesize: filesize,
        dev_major: dev_major, dev_minor: dev_minor,
        rdev_major: rdev_major, rdev_minor: rdev_minor,
        namesize: namesize, checksum: checksum, name: name, data: data
      )
    end

    def parse_odc(io, prefix)
      header = read_header(io, prefix, Format::HEADER_SIZES[:odc], "odc")
      body = header.byteslice(6, 70)
      unless header.byteslice(0, 6) == Format::MAGIC[:odc] && body.match?(/\A[0-7]{70}\z/)
        raise InvalidArchiveError, "malformed odc CPIO header"
      end

      dev = header.byteslice(6, 6).to_i(8)
      ino = header.byteslice(12, 6).to_i(8)
      mode = header.byteslice(18, 6).to_i(8)
      uid = header.byteslice(24, 6).to_i(8)
      gid = header.byteslice(30, 6).to_i(8)
      nlink = header.byteslice(36, 6).to_i(8)
      rdev = header.byteslice(42, 6).to_i(8)
      mtime = header.byteslice(48, 11).to_i(8)
      namesize = header.byteslice(59, 6).to_i(8)
      filesize = header.byteslice(65, 11).to_i(8)

      name = read_name(io, namesize)
      data = read_data(io, filesize)

      Entry.new(
        format: @format, ino: ino, mode: mode, uid: uid, gid: gid,
        nlink: nlink, mtime: mtime, filesize: filesize,
        dev_major: dev >> 8, dev_minor: dev & 0xFF,
        rdev_major: rdev >> 8, rdev_minor: rdev & 0xFF,
        namesize: namesize, checksum: 0, name: name, data: data
      )
    end

    def parse_binary(io, prefix)
      header = if prefix
                 prefix + read_exact(io, Format::HEADER_SIZES[:bin] - prefix.bytesize,
                                     "binary header")
               else
                 read_exact(io, Format::HEADER_SIZES[:bin], "binary header")
               end
      words = header.unpack(@endianness == :big ? "n13" : "v13")
      raise InvalidArchiveError, "invalid binary CPIO magic" unless words[0] == Format::BINARY_MAGIC

      dev, ino, mode, uid, gid, nlink, rdev = words[1, 7]
      mtime = (words[8] << 16) | words[9]
      namesize = words[10]
      filesize = (words[11] << 16) | words[12]

      name = read_name(io, namesize)
      skip_padding(io, namesize, 2)
      data = read_data(io, filesize)
      skip_padding(io, filesize, 2)

      Entry.new(
        format: @format, ino: ino, mode: mode, uid: uid, gid: gid,
        nlink: nlink, mtime: mtime, filesize: filesize,
        dev_major: dev >> 8, dev_minor: dev & 0xFF,
        rdev_major: rdev >> 8, rdev_minor: rdev & 0xFF,
        namesize: namesize, checksum: 0, name: name, data: data
      )
    end

    def read_name(io, namesize)
      raise InvalidArchiveError, "invalid entry name size #{namesize}" if namesize < 1

      bytes = read_exact(io, namesize, "entry name")
      raise InvalidArchiveError, "entry name is not NUL-terminated" unless bytes.getbyte(-1).zero?

      name = bytes.byteslice(0, namesize - 1)
      raise InvalidArchiveError, "entry name contains a NUL byte" if name.include?("\0")

      name
    end

    def read_data(io, filesize)
      return "".b if filesize.zero?

      read_exact(io, filesize, "entry data")
    end

    def read_exact(io, count, context)
      return "".b if count.zero?

      data = io.read(count)
      if data.nil? || data.bytesize != count
        got = data ? data.bytesize : 0
        raise TruncatedArchiveError,
              "unexpected end of archive while reading #{context} " \
              "(expected #{count} bytes, got #{got})"
      end
      data.b
    end

    def skip_padding(io, unpadded_size, alignment)
      pad = padding_for(unpadded_size, alignment)
      read_exact(io, pad, "entry padding") if pad.positive?
    end

    def padding_for(size, alignment)
      (alignment - (size % alignment)) % alignment
    end

    def verify_checksum!(name, data, expected)
      actual = data.bytes.sum & 0xFFFFFFFF
      return if actual == expected

      raise ChecksumError,
            "checksum mismatch for #{name.inspect}: header says #{expected}, " \
            "data sums to #{actual}"
    end

    def hardlink_donors
      groups = Hash.new { |hash, key| hash[key] = [] }
      @entries.each do |entry|
        next unless entry.nlink > 1 && entry.file?

        groups[[entry.dev_major, entry.dev_minor, entry.ino]] << entry
      end

      donors = {}
      groups.each_value do |list|
        next if list.size < 2

        donor = list.find { |entry| entry.filesize.positive? }
        next unless donor

        list.each do |entry|
          donors[entry] = donor.data if entry.filesize.zero?
        end
      end
      donors
    end

    def data_for(entry, donors)
      donors.fetch(entry, entry.data)
    end

    def skip_extraction?(entry)
      return false unless entry.special?

      warn "cpio: skipping special file #{entry.name.inspect}"
      true
    end

    def extraction_target(root, name)
      cleaned = name.to_s.b
      cleaned = cleaned.sub(%r{\A(?:\./)+}, "")
      cleaned = cleaned.sub(%r{\A/+}, "")
      parts = split_path_components(cleaned).reject { |part| part.empty? || part == "." }
      return nil if parts.empty?

      if parts.any? { |part| part == ".." }
        raise UnsafePathError, "refusing to extract entry with '..' path: #{name.inspect}"
      end

      path = File.expand_path(File.join(root, *parts))
      unless path == root || path.start_with?("#{root}#{File::SEPARATOR}")
        raise UnsafePathError, "refusing to extract entry outside destination: #{name.inspect}"
      end

      check_symlink_ancestors(root, parts[0...-1])
      path
    end

    def split_path_components(cleaned)
      if File::ALT_SEPARATOR
        cleaned.split(%r{[/\\]}, -1)
      else
        cleaned.split("/", -1)
      end
    end

    def check_symlink_ancestors(root, ancestor_parts)
      current = root
      ancestor_parts.each do |part|
        current = File.join(current, part)
        raise UnsafePathError, "refusing to traverse symlink at #{current.inspect}" if File.symlink?(current)
      end
    end

    def extract_to(entry, path, data)
      if entry.directory?
        FileUtils.mkdir_p(path)
        apply_metadata(entry, path)
      elsif entry.symlink?
        extract_symlink(entry, path, data)
      elsif entry.special?
        warn "cpio: skipping special file #{entry.name.inspect}"
      else
        extract_file(entry, path, data)
      end
      path
    end

    def extract_file(entry, path, data)
      raise UnsafePathError, "refusing to write through symlink at #{path.inspect}" if File.symlink?(path)

      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, data)
      apply_metadata(entry, path)
    end

    def extract_symlink(_entry, path, data)
      FileUtils.mkdir_p(File.dirname(path))
      File.unlink(path) if File.symlink?(path) || (File.exist?(path) && !File.directory?(path))
      File.symlink(data, path)
    end

    def apply_metadata(entry, path)
      begin
        File.chmod(entry.mode & 0o7777, path)
      rescue SystemCallError
        nil
      end

      return unless entry.mtime.to_i.positive?

      begin
        time = Time.at(entry.mtime)
        File.utime(time, time, path)
      rescue SystemCallError
        nil
      end
    end
  end
end
