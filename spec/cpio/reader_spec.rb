# frozen_string_literal: true

RSpec.describe Cpio::Reader do
  fixture_formats = {
    "newc.cpio" => :newc,
    "crc.cpio" => :crc,
    "odc.cpio" => :odc,
    "bin.cpio" => :bin
  }

  fixture_formats.each do |filename, format|
    context "with the #{format} fixture" do
      let(:path) { fixture_path(filename) }

      it "detects the format and parses all entries except the trailer" do
        reader = described_class.new(path).open
        expect(reader.format).to eq(format)
        expect(reader.entries.map(&:name)).to eq(
          ["dir", "dir/hello.txt", "link.txt", "empty.txt"]
        )
      end

      it "parses entry metadata and data" do
        entries = described_class.new(path).open.entries
        dir, hello, link, empty = entries

        expect(dir.directory?).to be(true)
        expect(dir.mode).to eq(0o040755)
        expect(dir.ino).to eq(1)
        expect(dir.nlink).to eq(2)
        expect(dir.mtime).to eq(1_700_000_000)

        expect(hello.file?).to be(true)
        expect(hello.mode).to eq(0o100644)
        expect(hello.ino).to eq(2)
        expect(hello.mtime).to eq(1_700_000_001)
        expect(hello.filesize).to eq(11)
        expect(hello.data).to eq("hello cpio\n")
        expect(hello.format).to eq(format)

        expect(link.symlink?).to be(true)
        expect(link.mode).to eq(0o120777)
        expect(link.data).to eq("dir/hello.txt")

        expect(empty.file?).to be(true)
        expect(empty.filesize).to eq(0)
        expect(empty.data).to eq("")
      end

      it "extracts files, directories, and symlinks" do
        Dir.mktmpdir do |dir|
          described_class.new(path).open.extract_all(dir)

          hello_path = File.join(dir, "dir", "hello.txt")
          expect(File.binread(hello_path)).to eq("hello cpio\n")
          expect(File.stat(hello_path).mode & 0o777).to eq(0o644)
          expect(File.stat(hello_path).mtime.to_i).to eq(1_700_000_001)

          expect(File.directory?(File.join(dir, "dir"))).to be(true)
          expect(File.stat(File.join(dir, "dir")).mode & 0o777).to eq(0o755)

          link_path = File.join(dir, "link.txt")
          expect(File.symlink?(link_path)).to be(true)
          expect(File.readlink(link_path)).to eq("dir/hello.txt")

          expect(File.binread(File.join(dir, "empty.txt"))).to eq("")
        end
      end

      it "exposes entries through list and each" do
        reader = described_class.open(path)
        expect(reader.list.map(&:name)).to eq(reader.entries.map(&:name))
        expect(reader.each.map(&:name)).to eq(reader.entries.map(&:name))
      end
    end
  end

  describe "reading from an IO" do
    it "parses the same entries as a path source" do
      File.open(fixture_path("newc.cpio"), "rb") do |io|
        reader = described_class.new(io).open
        expect(reader.entries.map(&:name)).to eq(
          ["dir", "dir/hello.txt", "link.txt", "empty.txt"]
        )
      end
    end
  end

  describe "CRC verification" do
    it "rejects an entry whose data does not match its checksum" do
      content = File.binread(fixture_path("crc.cpio"))
      offset = content.index("hello cpio\n")
      content.setbyte(offset, "H".ord)

      write_to_tempfile(content) do |path|
        expect { described_class.new(path).open }.to raise_error(
          Cpio::ChecksumError, /checksum mismatch/
        )
      end
    end

    it "can skip checksum verification explicitly" do
      content = File.binread(fixture_path("crc.cpio"))
      offset = content.index("hello cpio\n")
      content.setbyte(offset, "H".ord)

      write_to_tempfile(content) do |path|
        reader = described_class.new(path, verify_checksums: false).open
        expect(reader.entries.find { |e| e.name == "dir/hello.txt" }.data)
          .to eq("Hello cpio\n")
      end
    end
  end

  describe "error handling" do
    it "raises UnknownFormatError for non-CPIO input" do
      write_to_tempfile("not a cpio archive") do |path|
        expect { described_class.new(path).open }
          .to raise_error(Cpio::UnknownFormatError)
      end
    end

    it "raises TruncatedArchiveError for a cut-off archive" do
      content = File.binread(fixture_path("newc.cpio"))[0, 60]
      write_to_tempfile(content) do |path|
        expect { described_class.new(path).open }
          .to raise_error(Cpio::TruncatedArchiveError)
      end
    end

    it "raises InvalidArchiveError when the requested format does not match" do
      expect { described_class.new(fixture_path("newc.cpio"), format: :odc).open }
        .to raise_error(Cpio::InvalidArchiveError, /expected :odc/)
    end

    it "raises InvalidArchiveError for malformed header digits" do
      content = File.binread(fixture_path("newc.cpio"))
      content[10] = "z"
      write_to_tempfile(content) do |path|
        expect { described_class.new(path).open }
          .to raise_error(Cpio::InvalidArchiveError, /malformed/)
      end
    end
  end

  describe "extraction safety" do
    it "refuses entries whose name contains '..'" do
      archive = build_newc_archive([{ name: "../evil.txt", data: "bad" }])
      write_to_tempfile(archive) do |path|
        Dir.mktmpdir do |dir|
          expect { described_class.new(path).open.extract_all(dir) }
            .to raise_error(Cpio::UnsafePathError, /\.\./)
          expect(File.exist?(File.join(dir, "..", "evil.txt"))).to be(false)
        end
      end
    end

    it "refuses to extract through a symlink created from the archive" do
      entries = [
        { name: "escape", mode: 0o120777, data: "/tmp" },
        { name: "escape/evil.txt", data: "bad" }
      ]
      archive = build_newc_archive(entries)
      write_to_tempfile(archive) do |path|
        Dir.mktmpdir do |dir|
          expect { described_class.new(path).open.extract_all(dir) }
            .to raise_error(Cpio::UnsafePathError, /symlink/)
        end
      end
    end

    it "extracts data for every hardlink sharing an inode" do
      Dir.mktmpdir do |dir|
        archive = File.join(dir, "hardlinks.cpio")
        Cpio.create(archive) do |writer|
          writer.add_data("shared content", "a.txt", ino: 7, nlink: 2)
          writer.add_data("", "b.txt", ino: 7, nlink: 2)
        end

        out = File.join(dir, "out")
        Cpio.extract(archive, out)
        expect(File.binread(File.join(out, "a.txt"))).to eq("shared content")
        expect(File.binread(File.join(out, "b.txt"))).to eq("shared content")
      end
    end

    it "skips special files with a warning" do
      entries = [{ name: "null", mode: 0o020666 }]
      archive = build_newc_archive(entries)
      write_to_tempfile(archive) do |path|
        Dir.mktmpdir do |dir|
          expect do
            described_class.new(path).open.extract_all(dir)
          end.to output(/skipping special file/).to_stderr
          expect(File.exist?(File.join(dir, "null"))).to be(false)
        end
      end
    end
  end

  describe "old binary format in big-endian byte order" do
    it "parses entries written with big-endian 16-bit words" do
      mtime = 1_700_000_000
      fields = [0o070707, 0, 1, 0o100644, 0, 0, 1, 0,
                (mtime >> 16) & 0xFFFF, mtime & 0xFFFF, 8, 0, 5]
      trailer_fields = [0o070707, 0, 0, 0, 0, 0, 1, 0, 0, 0, 11, 0, 0]
      archive = fields.pack("n13").b + "big.txt\0".b + "hello".b + "\0".b
      archive << trailer_fields.pack("n13").b << "TRAILER!!!\0".b << "\0".b

      write_to_tempfile(archive) do |path|
        reader = described_class.new(path).open
        expect(reader.format).to eq(:bin)
        entry = reader.entries.first
        expect(entry.name).to eq("big.txt")
        expect(entry.mtime).to eq(mtime)
        expect(entry.data).to eq("hello")
      end
    end
  end

  describe "::open" do
    it "yields a reader and returns the block value" do
      result = described_class.open(fixture_path("newc.cpio")) do |reader|
        reader.entries.length
      end
      expect(result).to eq(4)
    end
  end
end
