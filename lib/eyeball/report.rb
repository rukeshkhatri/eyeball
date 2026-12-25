# frozen_string_literal: true

module Eyeball
  # Finds the changed parts on the pages and picks the pages to look at.
  class Report
    # A page and the changed parts on it, each with its conditions. +format+ is "csv" for bills.csv.
    Row = Struct.new(:page, :parts, :format)

    attr_reader :rows

    def initialize(pages, parts, address)
      @parts = parts
      @address = address
      @rows = rows_for(pages.all, parts)
      left = parts - found
      @rows += rows_for(pages.submits, left) if left.any?
    end

    # The parts that are on a page.
    def found
      @parts & rows.flat_map { |row| row.parts.keys }
    end

    # As few pages as possible that together show every part, if possible without an "if" on the way: first the one with
    # most of the parts, then the one with most of the rest, and so on. Each has only the parts that are new there.
    def fewest
      left = found
      sure = left.select { |part| rows.any? { |row| row.parts[part]&.empty? } }
      picked = []
      until left.empty?
        candidates = rows.map do |row|
          Row.new(row.page, row.parts.slice(*left).select { |part, conditions| conditions.empty? || !sure.include?(part) }, row.format)
        end
        picked << candidates.max_by { |row| score(row) }
        left -= picked.last.parts.keys
      end
      picked
    end

    private

    def rows_for(pages, parts)
      uses = uses(pages)
      rows = pages.to_h { |page| [page, Row.new(page, {})] }
      parts.each do |part|
        found = pages_with(part, uses)
        found = pages.select { |page| @address.seen?(page, [part.view]) }.to_h { |page| [page, []] } if found.empty? && part.view
        found.each { |page, conditions| rows[page].parts[part] = conditions }
      end
      rows.values.select { |row| row.parts.any? }.flat_map { |row| by_format(row) }
    end

    # { [piece, scope] => { page => conditions } }, so that each piece of code is asked once, not again for each page.
    def uses(pages)
      pages.each_with_object(Hash.new { |all, piece| all[piece] = {} }) do |page, uses|
        page.pieces.each { |piece, use| uses[[piece, use.scope]][page] = use.conditions }
      end
    end

    # bills and bills.csv are two pages to look at. What isn't a template goes with the first.
    def by_format(row)
      templates, others = row.parts.partition { |part, _| part.view }
      first, *more = templates.group_by { |part, _| row.page.format(part.view) }.sort_by { |format, _| format.to_s }
      [[first&.first, [*first&.last, *others]], *more].map { |format, parts| Row.new(row.page, parts.to_h, format) }
    end

    # { page => conditions } for the pages where all needs of a part are met.
    def pages_with(part, uses)
      found = part.needs.map do |need|
        uses.each_with_object({}) do |((piece, scope), pages), met|
          inside = need.call(piece, scope) or next
          pages.each { |page, conditions| met[page] = [met[page], conditions | inside].compact.min_by(&:size) }
        end
      end
      found = found.reject(&:empty?) if part.loose
      found.reduce { |all, more| all.slice(*more.keys).merge(more.slice(*all.keys)) { |_, *both| both.max_by(&:size) } } || {}
    end

    # If two pages show as much, better one that was opened before, then one that needs no record, then a short one.
    def score(row)
      path = row.page.path || row.page.routes.map { |route| route.path.spec.to_s }.min_by { |spec| [spec.count(":"), spec.size] }
      seen = @address.seen?(row.page, row.parts.keys.filter_map(&:view))
      [row.parts.values.count(&:empty?), row.parts.size, seen ? 1 : 0, -path.count(":"), -path.size]
    end
  end
end
