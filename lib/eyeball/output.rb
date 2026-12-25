# frozen_string_literal: true

module Eyeball
  # Writes a report down for people: the links, what to look at there, and what no page was found for.
  class Output
    # More names in one line, or files without a page, are only counted. So are more lines below one link.
    NAMES = 4
    LINES = 12

    # Tests and migrations. Nobody expects a page for these.
    NEVER = %r{\A(test|spec|db)/}

    # +parts+ are the parts of each changed file.
    def initialize(report, address, changes, parts, all: false)
      @report = report
      @address = address
      @changes = changes
      @parts = parts
      @all = all || changes.files?
      @rows = (@all ? report.rows : report.fewest).partition { |row| row.page.get? }.flatten
    end

    def to_s
      return "#{@changes}.".sub("what", "Nothing") if @parts.empty?
      return "No page found that uses #{@changes}#{": #{lost}" if lost && !@changes.files?}" if @rows.empty?

      pages = @rows.flat_map { |row| ["", "  #{address(row)}", *cut(lines(row), LINES).map { |line| "    #{line}" }] }
      [title, *pages, *(["", "No page found for #{lost}"] if lost)].join("\n")
    end

    # Links that can be opened, so none with an ":id" that is still to be filled in.
    def links
      @rows.map { |row| address(row) }.grep(/\Ahttp/).grep_v(%r{/:\w})
    end

    private

    def title
      count = @report.rows.size
      title = "#{count} #{count == 1 ? "page uses" : "pages use"} #{@changes}"
      title += ". Look at #{@rows.one? ? "this one" : "these #{@rows.size}"}, --all lists the rest" if @rows.size < count
      "#{title}:"
    end

    def address(row)
      @address.for(row.page, row.parts.keys.filter_map(&:view), row.format)
    end

    # One line for each file, or for each condition in it. Files with the same names share one: "en.yml, ne.yml: bills.due".
    def lines(row)
      lines = row.parts.group_by { |part, _| part.file }.flat_map do |file, parts|
        groups = parts.size > NAMES ? { [] => parts } : parts.group_by(&:last)
        groups.map { |conditions, some| [file, some.filter_map { |part, _| part.name }, conditions] }
      end
      lines.group_by { |file, names, conditions| [names.empty? ? file : names, conditions] }.map do |(names, conditions), same|
        line = same.map(&:first).join(", ")
        line += ": #{join(names)}" if names.is_a?(Array)
        line += "  (#{conditions.last(2).map { |condition| condition.truncate(60) }.join(", ")})" if conditions.any?
        line
      end
    end

    # The files that no page was found for, though one could show them.
    def lost
      @lost ||= begin
        missed = @parts.select { |change, parts| change.path && !change.path.match?(NEVER) && parts.any? && !parts.intersect?(@report.found) }
        paths = missed.keys.map(&:path).partition { |path| path.start_with?("app/") }.flatten
        (@all ? paths.join(", ") : join(paths)).presence
      end
    end

    def join(names)
      cut(names, NAMES).join(", ").sub(/, (and \d+ more)\z/, " \\1")
    end

    def cut(list, max)
      list.size > max ? [*list.first(max - 1), "and #{list.size - max + 1} more"] : list
    end
  end
end
