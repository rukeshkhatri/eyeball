# frozen_string_literal: true

module Eyeball
  # The templates Rails can find, by the name they are rendered with: "bills/_summary" => ["…/_summary.html.erb"].
  class Views
    # What people call a template: "bills/_summary" for bills/_summary.html.erb, "bills/index.rss" for index.rss.builder.
    def self.label(file)
      file.sub(/(\.html)?\.[^.]+\z/, "")
    end

    def initialize(folders)
      @files = {}
      folders.each do |folder|
        found = Dir.glob("**/*.*", base: folder).group_by { |file| file[%r{\A(?:.*/)?[^/.]+}] }
        found.each { |name, files| @files[name] ||= files.sort.map { |file| File.join(folder, file) } if name }
      end
    end

    # Finds a template the way Rails does: a name with a folder as it is, one without in each of the +prefixes+ first.
    # Returns names and their files, more than one only when +name+ has a "*" in it.
    def find(name, prefixes = [], partial: false)
      candidates = self.class.candidates(name, prefixes, partial)
      candidates.each do |candidate|
        found = candidate.include?("*") ? matches(candidate, partial) : @files.slice(candidate)
        return found if found.any?
      end
      {}
    end

    def self.candidates(name, prefixes, partial)
      folder, _, base = name.delete_prefix("/").rpartition("/")
      base = "_#{base}" if partial
      folder.empty? ? [*prefixes.map { |prefix| "#{prefix}/#{base}" }, base] : ["#{folder}/#{base}"]
    end

    private

    def matches(pattern, partial)
      return {} unless pattern.match?(/[a-z]/)

      @files.select { |name, _| File.fnmatch(pattern, name, File::FNM_PATHNAME) && File.basename(name).start_with?("_") == partial }
    end
  end
end
