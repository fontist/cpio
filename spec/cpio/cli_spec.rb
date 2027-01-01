# frozen_string_literal: true

RSpec.describe Cpio::CLI do
  def run_cli(*args)
    stdout = StringIO.new
    stderr = StringIO.new
    status = described_class.run(args, stdout: stdout, stderr: stderr)
    [status, stdout.string, stderr.string]
  end

  it "lists entries in an archive" do
    status, stdout, stderr = run_cli("list", fixture_path("newc.cpio"))
    expect(status).to eq(0)
    expect(stderr).to eq("")
    expect(stdout.split("\n")).to eq(["dir", "dir/hello.txt", "link.txt", "empty.txt"])
  end

  it "extracts an archive into a directory" do
    Dir.mktmpdir do |dir|
      out = File.join(dir, "out")
      status, _stdout, stderr = run_cli("extract", fixture_path("newc.cpio"), "-C", out)
      expect(status).to eq(0)
      expect(stderr).to eq("")
      expect(File.binread(File.join(out, "dir", "hello.txt"))).to eq("hello cpio\n")
    end
  end

  it "creates an archive from files" do
    Dir.mktmpdir do |dir|
      source = File.join(dir, "hello.txt")
      File.binwrite(source, "hi")
      archive = File.join(dir, "created.cpio")

      status, _stdout, stderr = run_cli("create", archive, "--format", "crc", source)
      expect(status).to eq(0)
      expect(stderr).to eq("")

      reader = Cpio::Reader.new(archive).open
      expect(reader.format).to eq(:crc)
      expect(reader.entries.map(&:name)).to eq(["hello.txt"])
      expect(reader.entries.first.data).to eq("hi")
    end
  end

  it "lists supported formats" do
    status, stdout, _stderr = run_cli("formats")
    expect(status).to eq(0)
    expect(stdout.split("\n")).to eq(%w[newc crc odc bin])
  end

  it "prints the version" do
    status, stdout, _stderr = run_cli("version")
    expect(status).to eq(0)
    expect(stdout).to include(Cpio::VERSION)
  end

  it "prints help" do
    status, stdout, _stderr = run_cli("--help")
    expect(status).to eq(0)
    expect(stdout).to include("Usage: rcpio COMMAND")
  end

  it "returns non-zero for unknown commands and missing arguments" do
    status, _stdout, stderr = run_cli("nope")
    expect(status).to eq(1)
    expect(stderr).to include("unknown command")

    status, _stdout, stderr = run_cli("list")
    expect(status).to eq(1)
    expect(stderr).to include("missing ARCHIVE")

    status, _stdout, stderr = run_cli("create", "x.cpio")
    expect(status).to eq(1)
    expect(stderr).to include("missing FILE")
  end
end
