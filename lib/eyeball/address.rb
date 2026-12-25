# frozen_string_literal: true

module Eyeball
  # Finds the link for a page: one that was opened before, or a new one with records from the database.
  class Address
    def initialize(log, host = nil)
      @log = log
      @host = host&.delete_suffix("/") || running_host
    end

    # A link, or for what happens after a form is sent, the name of that. +views+ are templates that the page should show,
    # and +format+ is "csv" for bills.csv.
    def for(page, views = [], format = nil)
      extension = ".#{format.sub("text", "txt")}" if format
      if page.path
        "#{@host}#{page.path}#{extension}"
      elsif page.get?
        @host + (opened(page, views, format) || "#{@log.front}#{shortest(page, format)}")
      else
        "after #{page.routes.first.verb} #{page.routes.first.path.spec.to_s.delete_suffix("(.:format)")}#{extension}"
      end
    end

    # Did it show all of these views when it was opened? Without views it's enough that it was opened in a browser.
    def seen?(page, views)
      @log.for(page).any? { |request| (views.any? || request.html?) && (views - request.views.to_a).empty? }
    end

    private

    # Where it was opened before: the latest request that showed most of the views.
    def opened(page, views, format)
      requests = @log.for(page).select { |request| (request.html? && !format) || request.views.to_a.intersect?(views) }
      requests.max_by { |request| [(request.views.to_a & views).size, -requests.index(request)] }&.path
    end

    # The route that needs the fewest records, with records from the database. There can be one for the format alone, like
    # get "/feed", format: "rss".
    def shortest(page, format)
      routes = page.routes.group_by { |route| route.defaults[:format]&.to_s }
      (routes[format] || routes[nil] || page.routes).map { |route| fill(route, format) }.min_by { |link| [link.count(":"), link.size] }
    end

    # What the app says about itself, with the port of the running server if there is one.
    def running_host
      config = Rails.application.config
      options = (config.action_mailer.default_url_options if config.respond_to?(:action_mailer)) || {}
      host, port = options[:host].to_s.split(":")
      port = options[:port] || port
      port = server_port || port || 3000 if [nil, "localhost"].include?(host)
      "#{options[:protocol].to_s[/\w+/] || "http"}://#{[host || "localhost", port].compact.join(":")}"
    end

    def server_port
      server = File.read(Rails.root.join("tmp/pids/server.pid")).to_i
      IO.popen(["lsof", "-nP", "-a", "-p", server.to_s, "-iTCP", "-sTCP:LISTEN", "-Fn"], err: File::NULL, &:read)[/:(\d+)$/, 1]
    rescue SystemCallError
      nil # not running, or no lsof here
    end

    # /customers/:customer_id/bills/:id with a real bill and its own customer. What isn't found stays as it is.
    def fill(route, format)
      controller = route.defaults[:controller]
      model = [controller, controller.split("/").last].filter_map { |name| Eyeball.constant(name.classify) }.find { |found| model?(found) }
      record = first(model)
      parts = route.required_parts.to_h { |part| [part, value(part.to_s, record) || ":#{part}"] }
      return route.format(parts) if format.nil? || route.defaults[:format]

      route.parts.include?(:format) ? route.format({ **parts, format: format }) : "#{route.format(parts)}?format=#{format}"
    end

    # Only reads columns and associations. A name in a route must never call something like bill.destroy.
    def value(part, record)
      return I18n.default_locale.to_s if part == "locale"
      return record&.to_param if part == "id"

      # :token is a column of the bill, :customer_id and :customer are its customer, :customer_token is a column of that
      column(record, part) || related(part.delete_suffix("_id"), record)&.to_param || column(related(part[/.+(?=_)/], record), part[/[^_]+\z/])
    end

    def column(record, name)
      record[name].presence&.to_s if record&.has_attribute?(name)
    end

    # The record's own customer, or any.
    def related(name, record)
      return unless name

      (record.public_send(name) if record && record.class.reflect_on_association(name)&.macro == :belongs_to) || first(Eyeball.constant(name.classify))
    end

    def first(model)
      model.first if model?(model)
    rescue StandardError
      nil # no database, or a model that needs something before it can be loaded
    end

    def model?(constant)
      defined?(ActiveRecord::Base) && constant && constant < ActiveRecord::Base && !constant.abstract_class?
    end
  end
end
