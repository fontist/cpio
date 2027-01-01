# frozen_string_literal: true

require "optparse"

module Cpio
  # Command-line interface for the rcpio executable.
  class CLI
    USAGE = <<~USAGE
      Usage: rcpio COMMAND [options] ...

      Commands:
        list ARCHIVE                  List archive entries
        extract ARCHIVE [-C DIR]      Extract archive entries (default DIR: .)
        create ARCHIVE FILE...        Create an archive from files/directories
        formats                       List supported CPIO formats
        version                       Show the rcpio version
        help                          Show this help

      Create options:
        -f, --format FORMAT           newc (default), crc, odc, or bin
    USAGE

    def self.run(argv = ARGV, stdout: $stdout, stderr: $stderr)
      new(stdout: stdout, stderr: stderr).run(argv)
    end

    def initialize(stdout: $stdout, stderr: $stderr)
      @stdout = stdout
      @stderr = stderr
    end

    def run(argv)
      args = argv.dup
      command = args.shift
      case command
      when "list", "t", "ls" then run_list(args)
      when "extract", "x" then run_extract(args)
      when "create", "c" then run_create(args)
      when "formats" then run_formats
      when "version", "-v", "--version" then run_version
      when "help", "-h", "--help", nil then run_help(command)
      else fail_with("unknown command: #{command}")
      end
    rescue Cpio::Error, ArgumentError, SystemCallError, OptionParser::ParseError => e
      @stderr.puts "rcpio: #{e.message}"
      1
    end

    private

    def run_list(args)
      archive = args.shift
      raise ArgumentError, "missing ARCHIVE argument" if archive.nil?
      raise ArgumentError, "unexpected arguments: #{args.join(" ")}" unless args.empty?

      Cpio.open(archive) do |reader|
        reader.entries.each { |entry| @stdout.puts(entry.name) }
      end
      0
    end

    def run_extract(args)
      directory = "."
      parser = OptionParser.new do |opts|
        opts.banner = "Usage: rcpio extract ARCHIVE [-C DIR]"
        opts.on("-C", "--directory DIR", "Extract into DIR (default: .)") do |dir|
          directory = dir
        end
      end
      parser.parse!(args)
      archive = args.shift
      raise ArgumentError, "missing ARCHIVE argument" if archive.nil?
      raise ArgumentError, "unexpected arguments: #{args.join(" ")}" unless args.empty?

      Cpio.open(archive) { |reader| reader.extract_all(directory) }
      0
    end

    def run_create(args)
      format = :newc
      parser = OptionParser.new do |opts|
        opts.banner = "Usage: rcpio create ARCHIVE [--format FORMAT] FILE..."
        opts.on("-f", "--format FORMAT", "Archive format (newc, crc, odc, bin)") do |value|
          format = Cpio::Format.normalize(value)
        end
      end
      parser.parse!(args)
      archive = args.shift
      raise ArgumentError, "missing ARCHIVE argument" if archive.nil?
      raise ArgumentError, "missing FILE arguments" if args.empty?

      Cpio.create(archive, format: format) do |writer|
        args.each do |path|
          stat = File.lstat(path)
          if stat.directory?
            writer.add_directory(path, cpio_path: File.basename(path))
          else
            writer.add_file(path, File.basename(path))
          end
        end
      end
      0
    end

    def run_formats
      @stdout.puts(Cpio::Format::SUPPORTED_FORMATS.join("\n"))
      0
    end

    def run_version
      @stdout.puts "rcpio #{Cpio::VERSION}"
      0
    end

    def run_help(command)
      @stdout.puts USAGE
      command.nil? ? 1 : 0
    end

    def fail_with(message)
      @stderr.puts "rcpio: #{message}"
      @stderr.puts USAGE
      1
    end
  end
end
