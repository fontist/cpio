# frozen_string_literal: true

RSpec.describe Cpio do
  it "has a version number" do
    expect(Cpio::VERSION).not_to be_nil
  end

  describe "::Format" do
    describe ".normalize" do
      it "accepts the four supported formats" do
        expect(Cpio::Format.normalize(:newc)).to eq(:newc)
        expect(Cpio::Format.normalize("crc")).to eq(:crc)
        expect(Cpio::Format.normalize(:odc)).to eq(:odc)
        expect(Cpio::Format.normalize(:bin)).to eq(:bin)
      end

      it "resolves aliases" do
        expect(Cpio::Format.normalize(:binary)).to eq(:bin)
        expect(Cpio::Format.normalize(:old_binary)).to eq(:bin)
        expect(Cpio::Format.normalize(:old_ascii)).to eq(:odc)
      end

      it "rejects unknown formats" do
        expect { Cpio::Format.normalize(:nope) }.to raise_error(ArgumentError, /unsupported CPIO format/)
        expect { Cpio::Format.normalize(nil) }.to raise_error(ArgumentError)
      end
    end

    describe ".detect" do
      it "detects newc, crc, and odc from their ASCII magic" do
        expect(Cpio::Format.detect("070701")).to eq(:newc)
        expect(Cpio::Format.detect("070702")).to eq(:crc)
        expect(Cpio::Format.detect("070707")).to eq(:odc)
      end

      it "detects the old binary format in both byte orders" do
        expect(Cpio::Format.detect([0o070707].pack("v"))).to eq(:bin)
        expect(Cpio::Format.detect([0o070707].pack("n"))).to eq(:bin)
      end

      it "returns nil for other data" do
        expect(Cpio::Format.detect("not a cpio archive")).to be_nil
        expect(Cpio::Format.detect("")).to be_nil
      end
    end

    describe ".format_name" do
      it "names each format" do
        expect(Cpio::Format.format_name(:newc)).to include("newc")
        expect(Cpio::Format.format_name(:crc)).to include("CRC")
        expect(Cpio::Format.format_name(:odc)).to include("ODC")
        expect(Cpio::Format.format_name(:bin)).to include("binary")
      end
    end
  end

  describe "::Entry" do
    it "defaults to a regular file with a NUL-terminated name size" do
      entry = Cpio::Entry.new(name: "file.txt")
      expect(entry).to be_file
      expect(entry).not_to be_directory
      expect(entry.namesize).to eq(9)
      expect(entry.filesize).to eq(0)
    end

    it "classifies file types from the mode bits" do
      expect(Cpio::Entry.new(mode: 0o040755)).to be_directory
      expect(Cpio::Entry.new(mode: 0o120777)).to be_symlink
      expect(Cpio::Entry.new(mode: 0o060644)).to be_block_device
      expect(Cpio::Entry.new(mode: 0o020644)).to be_char_device
      expect(Cpio::Entry.new(mode: 0o010644)).to be_fifo
      expect(Cpio::Entry.new(mode: 0o140644)).to be_socket
      expect(Cpio::Entry.new(mode: 0o020644)).to be_special
      expect(Cpio::Entry.new(mode: 0o100644)).not_to be_special
    end

    it "recognises the trailer entry" do
      expect(Cpio::Entry.new(name: "TRAILER!!!")).to be_trailer
      expect(Cpio::Entry.new(name: "file.txt")).not_to be_trailer
    end

    it "reports magic for its format" do
      expect(Cpio::Entry.new(format: :newc).magic).to eq("070701")
      expect(Cpio::Entry.new(format: :crc).magic).to eq("070702")
      expect(Cpio::Entry.new(format: :odc).magic).to eq("070707")
      expect(Cpio::Entry.new(format: :bin).magic).to eq(0o070707)
    end
  end
end
