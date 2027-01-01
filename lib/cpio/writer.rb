# frozen_string_literal: true

module Cpio
  # Writer for CPIO archives in the newc, crc, odc, and old binary formats.
  #
  # Entries are buffered and serialized by {#write}. The archive is terminated
  # by the standard TRAILER!!! entry and padded to a 512-byte block boundary.
  #
  # Legacy formats have narrow header fields: odc uses 6-octal-digit fields
  # (18 bits), and the old binary format uses 16-bit fields. Values that do not
  # fit raise {UnsupportedFeatureError} instead of being silently truncated.
  class Writer
    include Constants

    attr_reader :destination, :format, :entries

    def initialize(destination, format: :newc)
      @destination = destination
      @format = Format.normalize(format)
      @entries = []
      @next_ino = 1
      @bytes_written = 0
    end

    # Add a filesystem path (regular file, directory, or symlink) to the archive.
    #
    # @param file_path [String] path on disk
    # @param cpio_path [String, nil] name stored in the archive (defaults to basename)
    # @return [Entry]
    def add_file(file_path, cpio_path = nil)
      raise ArgumentError, "file not found: #{file_path}" unless File.exist?(file_path) || File.symlink?(file_path)

      stat = File.lstat(file_path)
      name = normalize_name(cpio_path || File.basename(file_path.to_s))
      data = file_data(file_path, stat)
      entry = entry_for(name, stat, data)
      @entries << entry
      entry
    end

    # Add raw bytes as a regular file entry.
    def add_data(data, name, mode: S_IFREG | 0o644, uid: 0, gid: 0,
                 mtime: Time.now.to_i, nlink: 1, ino: nil,
                 dev_major: 0, dev_minor: 0, rdev_major: 0, rdev_minor: 0)
      bytes = data.to_s.b
      entry = Entry.new(
        format: @format,
        ino: ino.nil? ? allocate_ino : ino,
        mode: mode, uid: uid, gid: gid, nlink: nlink,
        mtime: mtime.to_i, filesize: bytes.bytesize,
        dev_major: dev_major, dev_minor: dev_minor,
        rdev_major: rdev_major, rdev_minor: rdev_minor,
        name: normalize_name(name), data: bytes,
        checksum: @format == :crc ? checksum_for(bytes) : 0
      )
      @next_ino = [@next_ino, ino + 1].max unless ino.nil?
      @entries << entry
      entry
    end

    # Add a directory entry without touching the filesystem.
    def mkdir(name, mode: S_IFDIR | 0o755, uid: 0, gid: 0, mtime: Time.now.to_i,
              nlink: 2)
      add_data("", name, mode: mode, uid: uid, gid: gid, mtime: mtime, nlink: nlink)
    end

    # Add a directory from disk, recursing into its children when requested.
    #
    # Symlinks are not followed; they are added as symlink entries.
    # Children are added in sorted order for deterministic archives.
    def add_directory(dir_path, recursive: true, cpio_path: nil)
      stat = File.lstat(dir_path)
      raise ArgumentError, "not a directory: #{dir_path}" unless stat.directory?

      name = normalize_name(cpio_path || File.basename(dir_path.to_s))
      entry = entry_for(name, stat, "".b)
      @entries << entry

      if recursive
        Dir.children(dir_path).sort.each do |child|
          child_path = File.join(dir_path, child)
          child_name = name == "." ? child : "#{name}/#{child}"
          child_stat = File.lstat(child_path)
          if child_stat.directory?
            add_directory(child_path, recursive: true, cpio_path: child_name)
          else
            add_file(child_path, child_name)
          end
        end
      end

      entry
    end

    # Serialize the archive to the destination and return it.
    def write
      @bytes_written = 0
      if @destination.respond_to?(:write)
        write_stream(@destination)
      else
        File.open(@destination.to_s, "wb") { |io| write_stream(io) }
      end
      @destination
    end

    private

    def allocate_ino
      ino = @next_ino
      @next_ino += 1
      ino
    end

    def file_data(file_path, stat)
      if stat.symlink?
        File.readlink(file_path).b
      elsif stat.file?
        File.binread(file_path)
      else
        "".b
      end
    end

    def entry_for(name, stat, data)
      Entry.new(
        format: @format, ino: allocate_ino, mode: stat.mode,
        uid: stat.uid, gid: stat.gid, nlink: stat.nlink,
        mtime: stat.mtime.to_i, filesize: data.bytesize,
        dev_major: stat.dev_major, dev_minor: stat.dev_minor,
        rdev_major: stat.rdev_major, rdev_minor: stat.rdev_minor,
        name: name, data: data,
        checksum: @format == :crc ? checksum_for(data) : 0
      )
    end

    def normalize_name(name)
      value = name.to_s.b
      value = value.sub(%r{\A(?:\./)+}, "")
      value = value.sub(%r{\A/+}, "")
      raise ArgumentError, "entry name is empty" if value.empty?
      raise ArgumentError, "entry name contains a NUL byte" if value.include?("\0")

      raise ArgumentError, "entry name must not contain '..': #{name.inspect}" if split_name(value).include?("..")

      value
    end

    def split_name(value)
      File::ALT_SEPARATOR ? value.split(%r{[/\\]}) : value.split("/")
    end

    def write_stream(io)
      @entries.each { |entry| write_entry(io, entry) }
      write_entry(io, trailer_entry)
      pad = padding_for(@bytes_written, BLOCK_SIZE)
      emit(io, "\0".b * pad) if pad.positive?
    end

    def trailer_entry
      Entry.new(
        format: @format, ino: 0, mode: 0, uid: 0, gid: 0, nlink: 1,
        mtime: 0, filesize: 0, dev_major: 0, dev_minor: 0,
        rdev_major: 0, rdev_minor: 0, name: TRAILER_NAME, data: "".b
      )
    end

    def write_entry(io, entry)
      name = entry.name.to_s.b
      raise ArgumentError, "entry name is empty" if name.empty?
      raise ArgumentError, "entry name contains a NUL byte" if name.include?("\0")

      data = entry.data.to_s.b
      namesize = name.bytesize + 1
      case @format
      when :newc, :crc
        write_newc_entry(io, entry, name, namesize, data)
      when :odc
        write_odc_entry(io, entry, name, namesize, data)
      when :bin
        write_binary_entry(io, entry, name, namesize, data)
      end
    end

    def write_newc_entry(io, entry, name, namesize, data)
      filesize = data.bytesize
      checksum = @format == :crc ? checksum_for(data) : 0
      fields = [
        entry.ino, entry.mode, entry.uid, entry.gid, entry.nlink, entry.mtime,
        filesize, entry.dev_major, entry.dev_minor, entry.rdev_major,
        entry.rdev_minor, namesize, checksum
      ]
      fields.each { |value| check_range(value, 0xFFFFFFFF, @format) }
      header = Kernel.format(
        "%s%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x",
        Format::MAGIC.fetch(@format), *fields
      ).b
      payload = new_binary_string(header)
      payload << name << "\0".b
      payload << ("\0".b * padding_for(110 + namesize, 4))
      payload << data
      payload << ("\0".b * padding_for(filesize, 4))
      emit(io, payload)
    end

    def write_odc_entry(io, entry, name, namesize, data)
      filesize = data.bytesize
      dev = old_device(entry.dev_major, entry.dev_minor)
      rdev = old_device(entry.rdev_major, entry.rdev_minor)
      check_range(dev, 0o777777, :odc)
      check_range(entry.ino, 0o777777, :odc)
      check_range(entry.mode, 0o777777, :odc)
      check_range(entry.uid, 0o777777, :odc)
      check_range(entry.gid, 0o777777, :odc)
      check_range(entry.nlink, 0o777777, :odc)
      check_range(rdev, 0o777777, :odc)
      check_range(entry.mtime, 0o77777777777, :odc)
      check_range(namesize, 0o777777, :odc)
      check_range(filesize, 0o77777777777, :odc)

      header = Kernel.format(
        "%06o%06o%06o%06o%06o%06o%06o%06o%011o%06o%011o",
        0o070707, dev, entry.ino, entry.mode, entry.uid, entry.gid,
        entry.nlink, rdev, entry.mtime, namesize, filesize
      ).b
      payload = new_binary_string(header)
      payload << name << "\0".b << data
      emit(io, payload)
    end

    def write_binary_entry(io, entry, name, namesize, data)
      filesize = data.bytesize
      dev = old_device(entry.dev_major, entry.dev_minor)
      rdev = old_device(entry.rdev_major, entry.rdev_minor)
      [dev, entry.ino, entry.mode, entry.uid, entry.gid, entry.nlink,
       rdev, namesize].each { |value| check_range(value, 0xFFFF, :bin) }
      [entry.mtime, filesize].each { |value| check_range(value, 0xFFFFFFFF, :bin) }

      words = [
        0o070707, dev, entry.ino, entry.mode, entry.uid, entry.gid,
        entry.nlink, rdev,
        (entry.mtime >> 16) & 0xFFFF, entry.mtime & 0xFFFF,
        namesize,
        (filesize >> 16) & 0xFFFF, filesize & 0xFFFF
      ]
      payload = new_binary_string(words.pack("v13"))
      payload << name << "\0".b
      payload << ("\0".b * padding_for(namesize, 2))
      payload << data
      payload << ("\0".b * padding_for(filesize, 2))
      emit(io, payload)
    end

    def new_binary_string(content)
      string = "".b
      string << content
      string
    end

    def old_device(major, minor)
      check_range(major, 0xFF, @format)
      check_range(minor, 0xFF, @format)
      ((major & 0xFF) << 8) | (minor & 0xFF)
    end

    def check_range(value, maximum, format_name)
      number = value.to_i
      return unless number.negative? || number > maximum

      raise UnsupportedFeatureError,
            "#{format_name} format cannot represent #{value.inspect} " \
            "(allowed 0..#{maximum})"
    end

    def checksum_for(data)
      data.bytes.sum & 0xFFFFFFFF
    end

    def padding_for(size, alignment)
      (alignment - (size % alignment)) % alignment
    end

    def emit(io, bytes)
      io.write(bytes)
      @bytes_written += bytes.bytesize
    end
  end
end
