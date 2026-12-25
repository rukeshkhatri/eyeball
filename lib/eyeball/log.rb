# frozen_string_literal: true

module Eyeball
  # The pages that were really opened lately, read from the end of log/development.log.
  class Log
    # +views+ are the templates it showed, or nil if that isn't certain. +front+ is what comes before the path that the
    # routes know, like the account in "/acme/bills".
    Request = Struct.new(:path, :page, :format, :views, :front) do
      def html? = %w[HTML TURBO_STREAM */*].include?(format)
    end

    SIZE = 5_000_000

    def initialize(file)
      @requests = File.exist?(file) ? read(tail(file)).reverse : []
      @requests.select! { |request| request.front = front_of(request) }
    end

    # Requests for a page, the latest first.
    def for(page)
      @by_page ||= @requests.group_by(&:page)
      @by_page[page.name] || []
    end

    # What the app puts in front of its paths.
    def front
      @requests.first&.front
    end

    private

    def tail(file)
      File.open(file, "rb") do |io|
        io.seek(-SIZE, IO::SEEK_END) if io.size > SIZE
        io.read.force_encoding(Encoding::UTF_8).scrub
      end
    end

    # Lines of requests that ran at the same time are mixed, unless the log has a tag for each request.
    def read(text)
      paths = {}
      open = {}
      text.each_line.with_object([]) do |line, requests|
        tag = line[/\A(?:\[[^\]]*\] )*/]
        case line.delete_prefix(tag)
        when /\AStarted (\S+) "([^"]+)"/ then paths[tag] = ($2 if $1 == "GET")
        when /\AProcessing by (\S+)Controller#(\S+) as (\S+)/
          request = Request.new(paths[tag], "#{$1.underscore}##{$2}", $3, open[tag] ? nil : [])
          open[tag]&.views = nil
          open[tag] = request
        when /\A *Rendered (?:layout |collection of )?(\S+\.\S+)/ then open[tag]&.views&.push(Views.label($1))
        when /\ACompleted (\d+)/
          request = open.delete(tag)
          requests << request if request&.path && $1 == "200"
        end
      end
    end

    # Asks the routes, so that a path never ends up with the page of another request.
    def front_of(request)
      ["", request.path[%r{\A/[^/?]+}]].compact.find { |front| page_of(request.path.delete_prefix(front)) == request.page }
    end

    def page_of(path)
      route = Rails.application.routes.recognize_path(path.start_with?("/") ? path : "/#{path}")
      "#{route[:controller]}##{route[:action]}"
    rescue ActionController::RoutingError
      nil
    end
  end
end
