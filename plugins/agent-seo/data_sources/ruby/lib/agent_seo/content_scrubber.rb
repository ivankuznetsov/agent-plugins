# frozen_string_literal: true

require 'fileutils'
require 'pathname'

module AgentSeo
  # Formatting audit and optional cleaner retained behind the legacy
  # ContentScrubber name.
  #
  # The default audit reports invisible Unicode format controls and em dashes
  # without changing the source. An explicit output path (or clean: true)
  # writes a cleaned copy, by default under rewrites/.
  class ContentScrubber
    # Raised when a path would leave the invocation working directory.
    class PathNotAllowedError < ArgumentError; end

    FORMAT_CONTROL_PATTERN = /\p{Cf}/.freeze
    MARKDOWN_EXTENSIONS = %w[.md .markdown].freeze
    EM_DASH = '—'
    DEFAULT_OUTPUT_DIR = 'rewrites'

    attr_reader :stats

    def initialize
      reset_stats
    end

    # Audit content without changing it.
    #
    # @param content [String] The text content to inspect
    # @return [Array<String, Hash>] Unchanged content and audit statistics
    def scrub(content)
      reset_stats
      record_findings(content)
      [content.dup, @stats.dup]
    end

    # Remove format-control characters and replace em dashes with a spaced hyphen.
    #
    # @param content [String]
    # @return [Array<String, Hash>] Cleaned content and audit statistics
    def clean(content)
      reset_stats
      record_findings(content)
      cleaned = clean_text(content)
      @stats[:content_changed] = cleaned != content
      [cleaned, @stats.dup]
    end

    # Compatibility helper that returns the original content after auditing it.
    def self.scrub_content(content, verbose: false)
      audited_content, stats = new.scrub(content)
      print_stats(stats) if verbose
      audited_content
    end

    # Clean content in memory. Does not write a file.
    def self.clean_content(content, verbose: false)
      cleaned, stats = new.clean(content)
      print_stats(stats) if verbose
      cleaned
    end

    # Audit a file, or write a cleaned copy when output_path or clean: true is
    # given. The default destination is rewrites/<stem>-scrubbed.md. In-place
    # writes are allowed only when output_path resolves to the same file as the
    # input. Existing destinations are refused unless that in-place case applies.
    def self.scrub_file(file_path, output_path: nil, verbose: false, clean: false)
      validate_file_path!(file_path)
      content = File.read(file_path, encoding: 'UTF-8')

      if output_path || clean
        destination = resolve_output_path!(file_path, output_path)
        write_cleaned_result(content, destination, input_path: file_path, verbose: verbose)
      else
        _audited_content, stats = new.scrub(content)
        print_stats(stats) if verbose
        stats
      end
    end

    # Write cleaned content to output_path (must stay inside the working
    # directory). Used by the CLI for stdin. Does not overwrite an existing
    # file.
    def self.write_cleaned_content(content, output_path, verbose: false)
      destination = resolve_output_path!(nil, output_path)
      write_cleaned_result(content, destination, input_path: nil, verbose: verbose)
    end

    def self.write_cleaned_result(content, destination, input_path: nil, verbose: false)
      cleaned, stats = new.clean(content)
      write_cleaned_file!(input_path, destination, cleaned)
      stats = stats.merge(output_path: destination)
      print_stats(stats) if verbose
      stats
    end
    private_class_method :write_cleaned_result

    def self.report_lines(stats)
      summary_lines(stats) + Array(stats[:findings]).map { |finding| finding_line(finding) }
    end

    def self.summary_lines(stats)
      changed = stats[:content_changed] ? 'yes' : 'no'
      lines = [
        'Formatting Audit Complete:',
        "  - Format-control characters detected: #{stats[:format_controls_detected]}",
        "  - Em dashes detected: #{stats[:emdashes_detected]}",
        "  - Content changed: #{changed}"
      ]
      lines << "  - Output written: #{stats[:output_path]}" if stats[:output_path]
      lines
    end
    private_class_method :summary_lines

    def self.finding_line(finding)
      format('  - %<codepoint>s %<kind>s at line %<line>d, column %<column>d', finding)
    end
    private_class_method :finding_line

    def self.print_stats(stats)
      puts report_lines(stats)
    end
    private_class_method :print_stats

    def self.clean_text(content)
      without_controls = content.gsub(FORMAT_CONTROL_PATTERN, '')
      without_controls
        .gsub(/[ \t]*—[ \t]*(?=\r?\n|\z)/, ' -')
        .gsub(/[ \t]*—[ \t]*/, ' - ')
    end

    # Resolve dest inside the working directory. missing: the file need not exist.
    def self.resolve_inside_project!(path, must_exist: false)
      root = File.realpath(Dir.pwd)
      absolute = File.expand_path(path, Dir.pwd)

      if must_exist
        real_path = File.realpath(absolute)
      else
        ancestor = absolute
        until File.exist?(ancestor)
          raise ArgumentError, 'formatting audit refuses symlinks' if File.symlink?(ancestor)

          parent = File.dirname(ancestor)
          if parent == ancestor
            raise PathNotAllowedError, "path is outside the working directory: #{path}"
          end

          ancestor = parent
        end
        real_ancestor = File.realpath(ancestor)
        remainder = Pathname.new(absolute).relative_path_from(Pathname.new(ancestor))
        if remainder.each_filename.include?('..')
          raise PathNotAllowedError, "path is outside the working directory: #{path}"
        end

        real_path = File.expand_path(File.join(real_ancestor, remainder.to_s))
      end

      return real_path if real_path == root || real_path.start_with?(root + File::SEPARATOR)

      raise PathNotAllowedError, "path is outside the working directory: #{path}"
    end
    private_class_method :resolve_inside_project!

    def self.validate_within_project!(file_path)
      resolve_inside_project!(file_path, must_exist: true)
    end
    private_class_method :validate_within_project!

    def self.validate_file_path!(file_path)
      stat = File.lstat(file_path)
      raise ArgumentError, 'formatting audit refuses symlinks' if stat.symlink?
      raise ArgumentError, 'formatting audit requires a regular file' unless stat.file?

      validate_within_project!(file_path)
      return if MARKDOWN_EXTENSIONS.include?(File.extname(file_path).downcase)

      raise ArgumentError, 'formatting audit accepts only .md or .markdown files'
    end
    private_class_method :validate_file_path!

    def self.default_output_path(file_path)
      if file_path.nil?
        return File.join(DEFAULT_OUTPUT_DIR, 'stdin-scrubbed.md')
      end

      ext = File.extname(file_path)
      ext = '.md' if ext.empty?
      stem = File.basename(file_path, File.extname(file_path))
      File.join(DEFAULT_OUTPUT_DIR, "#{stem}-scrubbed#{ext}")
    end
    private_class_method :default_output_path

    def self.resolve_output_path!(input_path, output_path)
      destination = output_path.nil? || output_path.strip.empty? ? default_output_path(input_path) : output_path
      unless MARKDOWN_EXTENSIONS.include?(File.extname(destination).downcase)
        raise ArgumentError, 'formatting audit accepts only .md or .markdown files'
      end
      raise ArgumentError, 'formatting audit refuses symlinks' if File.symlink?(destination)

      resolve_inside_project!(destination, must_exist: File.exist?(destination))
    end
    private_class_method :resolve_output_path!

    def self.write_cleaned_file!(input_path, destination, cleaned)
      input_real = input_path && File.exist?(input_path) ? File.realpath(input_path) : nil
      in_place = input_real && File.exist?(destination) && File.realpath(destination) == input_real

      if File.exist?(destination) && !in_place
        raise ArgumentError,
              "refuses to overwrite an existing file: #{destination}; name a new path or the exact input path"
      end

      FileUtils.mkdir_p(File.dirname(destination))
      File.write(destination, cleaned, encoding: 'UTF-8')
    end
    private_class_method :write_cleaned_file!

    private

    def clean_text(content)
      self.class.clean_text(content)
    end

    def record_findings(content)
      @stats[:findings] = audit_findings(content)
      @stats[:format_controls_detected] = @stats[:findings].count { |finding| finding[:kind] == 'format_control' }
      @stats[:emdashes_detected] = @stats[:findings].count { |finding| finding[:kind] == 'em_dash' }
    end

    def audit_findings(content)
      content.each_line.with_index(1).flat_map do |line, line_number|
        findings_for_line(line, line_number)
      end
    end

    def findings_for_line(line, line_number)
      line.each_char.with_index(1).filter_map do |character, column_number|
        kind = finding_kind(character)
        next unless kind

        { kind: kind, codepoint: format('U+%04X', character.ord), line: line_number, column: column_number }
      end
    end

    def finding_kind(character)
      if FORMAT_CONTROL_PATTERN.match?(character)
        'format_control'
      elsif character == EM_DASH
        'em_dash'
      end
    end

    def reset_stats
      @stats = {
        format_controls_detected: 0,
        emdashes_detected: 0,
        findings: [],
        content_changed: false
      }
    end
  end
end
