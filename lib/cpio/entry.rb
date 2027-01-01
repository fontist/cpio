# frozen_string_literal: true

module Cpio
  # One entry in a CPIO archive: metadata from the header plus its data bytes.
  #
  # Names and data are kept as binary strings so arbitrary filename bytes and
  # file contents round-trip without encoding conversion.
  class Entry
    include Constants

    ATTRS = %i[
      format ino mode uid gid nlink mtime filesize
      dev_major dev_minor rdev_major rdev_minor
      namesize checksum name data
    ].freeze

    attr_accessor(*ATTRS)

    def initialize(attributes = {})
      @format = attributes.fetch(:format, :newc)
      @ino = attributes.fetch(:ino, 0)
      @mode = attributes.fetch(:mode, S_IFREG | 0o644)
      @uid = attributes.fetch(:uid, 0)
      @gid = attributes.fetch(:gid, 0)
      @nlink = attributes.fetch(:nlink, 1)
      @mtime = attributes.fetch(:mtime, 0)
      @dev_major = attributes.fetch(:dev_major, 0)
      @dev_minor = attributes.fetch(:dev_minor, 0)
      @rdev_major = attributes.fetch(:rdev_major, 0)
      @rdev_minor = attributes.fetch(:rdev_minor, 0)
      @name = attributes.fetch(:name, "").to_s.b
      @data = attributes.fetch(:data, "").to_s.b
      @filesize = attributes.fetch(:filesize, @data.bytesize)
      @namesize = attributes.fetch(:namesize, @name.bytesize + 1)
      @checksum = attributes.fetch(:checksum, 0)
    end

    def magic
      Format.magic_for(@format)
    end

    def path
      @name
    end

    def size
      @filesize
    end

    def directory?
      (@mode & S_IFMT) == S_IFDIR
    end

    def file?
      (@mode & S_IFMT) == S_IFREG
    end

    alias regular? file?

    def symlink?
      (@mode & S_IFMT) == S_IFLNK
    end

    def block_device?
      (@mode & S_IFMT) == S_IFBLK
    end

    def char_device?
      (@mode & S_IFMT) == S_IFCHR
    end

    def device?
      block_device? || char_device?
    end

    def fifo?
      (@mode & S_IFMT) == S_IFIFO
    end

    def socket?
      (@mode & S_IFMT) == S_IFSOCK
    end

    def special?
      device? || fifo? || socket?
    end

    def trailer?
      @name == TRAILER_NAME
    end
  end
end
