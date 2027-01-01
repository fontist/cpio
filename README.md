# Cpio

Pure Ruby reader and writer for CPIO archives, supporting both the old and
new CPIO formats.

## Supported formats

| Format  | Magic            | Description                                         | Read | Write |
|---------|------------------|-----------------------------------------------------|------|-------|
| `newc`  | `070701`         | SVR4 portable ASCII format (no checksum)            | yes  | yes   |
| `crc`   | `070702`         | SVR4 portable ASCII format with byte-sum checksum   | yes  | yes   |
| `odc`   | `070707`         | Old portable ASCII format (octal fields)            | yes  | yes   |
| `bin`   | `070707` (16-bit)| Old binary format (both little- and big-endian)     | yes  | yes   |

The format is detected automatically when reading. The writer emits a
standard `TRAILER!!!` entry and pads the archive to a 512-byte block.

## Installation

Add this line to your application's Gemfile:

```ruby
gem "cpio"
```

And then execute:

    bundle install

Or install it yourself as:

    gem install cpio

## Usage

### List entries

```ruby
require "cpio"

Cpio.list("archive.cpio").each do |entry|
  puts "#{entry.name} (#{entry.filesize} bytes)"
end
```

### Read an archive

```ruby
Cpio.open("archive.cpio") do |reader|
  reader.format # => :newc
  reader.entries.each do |entry|
    entry.name        # => "dir/file.txt"
    entry.mode        # => 0100644
    entry.mtime       # => Unix timestamp
    entry.data        # => binary String
    entry.directory?  # => false
    entry.symlink?    # => false
  end
end
```

`Cpio.open` without a block returns an open `Cpio::Reader`, and
`Cpio::Reader.new(path).open` works too. Both paths and seekable IO objects
are accepted as sources.

### Extract an archive

```ruby
Cpio.extract("archive.cpio", "output/")
```

or, with a reader:

```ruby
Cpio.open("archive.cpio") do |reader|
  reader.extract_all("output/")
  reader.extract_entry("dir/file.txt", "output/file.txt")
end
```

Entry names are confined to the destination directory: names containing `..`
or paths that would traverse a symlink created from the archive raise
`Cpio::UnsafePathError`. Device nodes, FIFOs, and sockets are skipped with a
warning.

### Create an archive

```ruby
Cpio.create("archive.cpio", format: :newc) do |writer|
  writer.mkdir("dir")
  writer.add_data("hello world\n", "dir/hello.txt", mtime: Time.now.to_i)
  writer.add_file("local-file.txt")
  writer.add_directory("local-dir", recursive: true)
end
```

Supported writer formats are `:newc` (default), `:crc`, `:odc`, and `:bin`.
Legacy formats have narrower fields: `odc` uses 6-octal-digit fields (18 bits)
and `bin` uses 16-bit fields, with 32-bit timestamps and sizes. Values that do
not fit raise `Cpio::UnsupportedFeatureError` rather than being truncated.

`Cpio.create` returns the destination; you can also drive `Cpio::Writer`
directly:

```ruby
writer = Cpio::Writer.new("archive.cpio", format: :crc)
writer.add_data("payload", "data.bin")
writer.write
```

### CRC verification

`crc` archives store the sum of the data bytes modulo 2^32. `Cpio::Reader`
verifies this checksum by default and raises `Cpio::ChecksumError` on a
mismatch. Pass `verify_checksums: false` to skip the check:

```ruby
Cpio::Reader.new("archive.cpio", verify_checksums: false).open
```

### Command line

The gem installs `rcpio`:

```sh
rcpio list archive.cpio
rcpio extract archive.cpio -C output/
rcpio create archive.cpio --format newc file.txt dir/
rcpio formats
```

## Error classes

All errors inherit from `Cpio::Error`:

* `Cpio::UnknownFormatError` — input magic is not a supported CPIO format
* `Cpio::TruncatedArchiveError` — archive ends mid-header or mid-entry
* `Cpio::InvalidArchiveError` — malformed header, bad magic, or format mismatch
* `Cpio::ChecksumError` — crc-format data does not match its header checksum
* `Cpio::UnsupportedFeatureError` — a value does not fit a legacy format
* `Cpio::UnsafePathError` — extraction would escape the destination directory

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then run
`bundle exec rake` to run the tests and RuboCop.

## Contributing

Bug reports and pull requests are welcome on GitHub at
https://github.com/fontist/cpio.

## Code of Conduct

Everyone interacting in the Cpio project's codebases, issue trackers, chat
rooms and mailing lists is expected to follow the
[code of conduct](https://github.com/fontist/cpio/blob/master/CODE_OF_CONDUCT.md).
