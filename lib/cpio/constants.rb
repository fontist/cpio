# frozen_string_literal: true

module Cpio
  # Constants shared by the CPIO readers, writers, and entries.
  module Constants
    TRAILER_NAME = "TRAILER!!!"

    # CPIO archives are conventionally padded to a 512-byte block boundary.
    BLOCK_SIZE = 512

    S_IFMT   = 0o170000
    S_IFSOCK = 0o140000
    S_IFLNK  = 0o120000
    S_IFREG  = 0o100000
    S_IFBLK  = 0o060000
    S_IFDIR  = 0o040000
    S_IFCHR  = 0o020000
    S_IFIFO  = 0o010000
  end
end
