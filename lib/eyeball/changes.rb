# frozen_string_literal: true

require "open3"
require "stringio"

module Eyeball
  # The files that git says have changed, new ones included. Paths are relative to +root+.
  class Changes
    EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

    # +path+ is nil when the file was deleted and +old_path+ nil when it is new. +lines+ are the numbers of the changed
    # lines and +before+ is the old content.
    Change = Struct.new(:path, :old_path, :lines, :before)

    # +arguments+ are a branch or a commit to compare with, or files and folders to take as if all in them had changed.
    def initialize(root, arguments = [])
      @root = root.to_s
      @arguments = arguments
      @files = files(arguments)
      @base = base unless files?
    end

    def files?
      @files.any?
    end

    def to_a
      @to_a ||= files? ? @files.map { |path| added(path) } : tracked + untracked
    end

    def to_s
      files? ? @arguments.join(", ") : "what changed #{@since}"
    end

    private

    # What git knows below these paths. Nothing if the only argument is no path, because then it's a branch or commit.
    def files(paths)
      paths.flat_map do |path|
        found = split("ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", path).select { |file| File.file?(File.join(@root, file)) }
        raise Error, "there is no file #{path}" if found.empty? && paths.size > 1

        found
      end
    end

    def base
      return default_base if @arguments.empty?

      name = @arguments.first
      @since = "since #{name}"
      commit(name) || raise(Error, "there is no file, branch or commit #{name}")
    end

    # Where this branch left the main branch. On the main branch: what isn't committed or pushed yet, else the last commit.
    def default_base
      main = [git("symbolic-ref", "--short", "refs/remotes/origin/HEAD"), "origin/main", "origin/master", "main", "master"].compact.find { |name| commit(name) }
      base = git("merge-base", "HEAD", main) if main
      base ||= commit("HEAD") || raise(Error, "there is no git commit here to compare with")
      return base.tap { @since = "since #{main}" } if base != commit("HEAD")
      return base.tap { @since = "since the last commit" } if git("status", "--porcelain", "--", ".")

      @since = "in the last commit"
      commit("HEAD~1") || EMPTY_TREE
    end

    def tracked
      fields = split("diff", "--raw", "--no-abbrev", "-z", "-M", "--relative", @base)
      found = []
      until fields.empty?
        blob, status = fields.shift.split.values_at(2, 4)
        old_path = fields.shift
        path = status.start_with?("R", "C") ? fields.shift : old_path
        found << [blob, (path unless status == "D"), (old_path unless status == "A")]
      end
      texts = read(found.map(&:first))
      found.map { |blob, path, old_path| Change.new(path, old_path, lines[path] || [], texts[blob]) }
    end

    def untracked
      split("ls-files", "--others", "--exclude-standard", "-z").map { |path| added(path) }
    end

    def added(path)
      Change.new(path, nil, [])
    end

    # The old contents, as { blob => text }. All with one command, because it takes long to start one for each.
    def read(blobs)
      output = StringIO.new(git("cat-file", "--batch", input: blobs.join("\n")).to_s.b)
      blobs.to_h do |blob|
        size = output.gets.to_s[/ (\d+)$/, 1]
        [blob, size && output.read(size.to_i + 1).byteslice(0...-1).force_encoding(Encoding::UTF_8)]
      end
    end

    # The numbers of the changed lines, by file. Where lines were only taken out, it's the one before them.
    def lines
      @lines ||= begin
        path = nil
        diff = git("diff", "-U0", "-M", "--relative", "--no-color", "--no-ext-diff", "--no-textconv", "--src-prefix=a/", "--dst-prefix=b/", @base).to_s
        diff.each_line.with_object({}) do |line, lines|
          case line
          when %r{\A\+\+\+ (?:b/)?(.+?)\t?$} then path = $1
          when /\A@@ -\S+ \+(\d+)(?:,(\d+))? @@/ then (lines[path] ||= []).push(*$1.to_i...($1.to_i + [($2 || 1).to_i, 1].max))
          end
        end
      end
    end

    def commit(name)
      git("rev-parse", "--verify", "--quiet", "#{name}^{commit}")
    end

    def split(*)
      git(*).to_s.split("\0")
    end

    # What git prints, or nil if that is nothing or an error.
    def git(*arguments, input: nil)
      output, _, status = Open3.capture3("git", "-c", "core.quotepath=false", "-C", @root, *arguments, stdin_data: input.to_s)
      output = output.dup.force_encoding(Encoding::UTF_8)
      output = output.strip unless input || arguments.include?("-z")
      output if status.success? && !output.empty?
    end
  end
end
