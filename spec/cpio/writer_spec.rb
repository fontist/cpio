# frozen_string_literal: true

RSpec.describe Cpio::Writer do
  formats = %i[newc crc odc bin]

  def read_entries(archive)
    Cpio::Reader.new(archive).open.entries
  end

  formats.each do |format|
    context "with format #{format}" do
      it "round-trips entries through Reader" do
        Dir.mktmpdir do |dir|
          archive = File.join(dir, "test.cpio")
          Cpio.create(archive, format: format) do |writer|
            writer.mkdir("dir")
            writer.add_data("hello world", "dir/file.txt",
                            mode: 0o100640, mtime: 1_700_000_123)
            writer.add_data("", "empty.txt")
          end

          expect(File.binread(archive).bytesize % 512).to eq(0)
          entries = read_entries(archive)
          expect(entries.map(&:name)).to eq(["dir", "dir/file.txt", "empty.txt"])

          file = entries[1]
          expect(file.format).to eq(format)
          expect(file.mode).to eq(0o100640)
          expect(file.mtime).to eq(1_700_000_123)
          expect(file.data).to eq("hello world")
          expect(file.filesize).to eq(11)
          expect(entries[0]).to be_directory
          expect(entries[2].filesize).to eq(0)
        end
      end

      it "writes an archive with only a trailer when empty" do
        Dir.mktmpdir do |dir|
          archive = File.join(dir, "empty.cpio")
          Cpio.create(archive, format: format) { |_writer| }
          expect(read_entries(archive)).to eq([])
          expect(File.binread(archive).bytesize % 512).to eq(0)
          expect(Cpio::Format.detect(File.binread(archive)[0, 6])).to eq(format)
        end
      end
    end
  end

  it "writes the expected magic for each format" do
    Dir.mktmpdir do |dir|
      %i[newc crc odc].each do |format|
        archive = File.join(dir, "#{format}.cpio")
        Cpio.create(archive, format: format) { |w| w.add_data("x", "x") }
        expect(File.binread(archive)[0, 6]).to eq(Cpio::Format::MAGIC.fetch(format))
      end

      archive = File.join(dir, "bin.cpio")
      Cpio.create(archive, format: :bin) { |w| w.add_data("x", "x") }
      expect(File.binread(archive)[0, 2].unpack1("v")).to eq(0o070707)
    end
  end

  it "computes the crc checksum as the sum of data bytes" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "crc.cpio")
      Cpio.create(archive, format: :crc) { |w| w.add_data("abc", "a.txt") }
      raw = File.binread(archive)
      expect(raw[102, 8]).to eq("00000126")
    end
  end

  it "adds filesystem files, directories, and symlinks recursively" do
    Dir.mktmpdir do |dir|
      src = File.join(dir, "src")
      FileUtils.mkdir_p(File.join(src, "sub"))
      File.binwrite(File.join(src, "a.txt"), "alpha")
      File.binwrite(File.join(src, "sub", "b.txt"), "beta")
      File.symlink("a.txt", File.join(src, "link.txt"))

      archive = File.join(dir, "fs.cpio")
      Cpio.create(archive) do |writer|
        writer.add_directory(src, cpio_path: "src")
      end

      entries = read_entries(archive)
      by_name = entries.to_h { |entry| [entry.name, entry] }
      expect(by_name.keys).to eq(
        ["src", "src/a.txt", "src/link.txt", "src/sub", "src/sub/b.txt"]
      )
      expect(by_name["src/a.txt"].data).to eq("alpha")
      expect(by_name["src/link.txt"]).to be_symlink
      expect(by_name["src/link.txt"].data).to eq("a.txt")
      expect(by_name["src/sub/b.txt"].data).to eq("beta")

      out = File.join(dir, "out")
      Cpio.extract(archive, out)
      expect(File.binread(File.join(out, "src", "sub", "b.txt"))).to eq("beta")
      expect(File.readlink(File.join(out, "src", "link.txt"))).to eq("a.txt")
    end
  end

  it "normalises entry names and rejects traversal names" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "names.cpio")
      writer = described_class.new(archive)
      expect { writer.add_data("x", "../escape") }.to raise_error(ArgumentError, /\.\./)
      expect { writer.add_data("x", "") }.to raise_error(ArgumentError, /empty/)
      expect(writer.add_data("x", "./dir/file.txt").name).to eq("dir/file.txt")
      expect(writer.add_data("x", "/abs/file.txt").name).to eq("abs/file.txt")
    end
  end

  it "rejects unsupported formats" do
    expect { described_class.new("x.cpio", format: :zip) }
      .to raise_error(ArgumentError, /unsupported CPIO format/)
  end

  it "refuses values that do not fit the legacy formats" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "limits.cpio")

      writer = described_class.new(archive, format: :odc)
      writer.add_data("x", "x", ino: 0o1000000)
      expect { writer.write }.to raise_error(Cpio::UnsupportedFeatureError, /odc/)

      writer = described_class.new(archive, format: :bin)
      writer.add_data("x", "big", uid: 0x10000)
      expect { writer.write }.to raise_error(Cpio::UnsupportedFeatureError, /bin/)

      writer = described_class.new(archive, format: :bin)
      writer.add_data("x", "n" * 65_536)
      expect { writer.write }.to raise_error(Cpio::UnsupportedFeatureError, /bin/)
    end
  end

  it "writes to an IO destination" do
    buffer = StringIO.new("".b)
    writer = described_class.new(buffer, format: :newc)
    writer.add_data("x", "x")
    writer.write
    expect(buffer.string.bytesize % 512).to eq(0)

    buffer.rewind
    expect(Cpio::Reader.new(buffer).open.entries.map(&:name)).to eq(["x"])
  end

  it "supports Cpio.create with no block" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "empty.cpio")
      expect(Cpio.create(archive)).to eq(archive)
      expect(read_entries(archive)).to eq([])
    end
  end
end
