# frozen_string_literal: true

module Eyeball
  # The pages of the app: its GET routes, mailer previews and the files in public/.
  class Pages
    # Rails' own pages, like the inbox for testing incoming mail.
    INTERNAL = %r{\A(rails|active_storage|action_mailbox|turbo)/}

    # A page without any code, like public/404.html.
    Static = Struct.new(:path, :pieces) do
      def name = path
      def get? = true
    end

    def initialize(sources)
      @sources = sources
      @views = Hash.new { |all, folders| all[folders] = Views.new(folders) }
    end

    def all
      @all ||= routes(get: true) + components + previews + statics
    end

    # What runs when a form is sent, a button deletes something and so on. There is no link to these.
    def submits
      @submits ||= routes(get: false)
    end

    private

    def routes(get:)
      app = Rails.application
      app.respond_to?(:reload_routes_unless_loaded) ? app.reload_routes_unless_loaded : app.reload_routes!
      routes = app.routes.routes.select do |route|
        route.defaults[:controller] && route.defaults[:action] && !route.internal && route.verb.to_s.match?(/\A\z|GET/) == get
      end
      routes.group_by { |route| route.defaults.values_at(:controller, :action) }.filter_map do |(name, action), group|
        page("#{name.camelize}Controller", action, routes: group) unless name.match?(INTERNAL)
      end
    end

    # The React pages that are named in the routes, with Inertia: inertia "about" => "About"
    def components
      return [] unless defined?(InertiaRails)

      Rails.application.routes.routes.select { |route| route.defaults[:component] }.filter_map do |route|
        page("InertiaRails::StaticController", "static", view: route.defaults[:component].to_s, path: route.path.spec.to_s.delete_suffix("(.:format)"))
      end
    end

    def previews
      return [] unless defined?(ActionMailer::Preview)

      ActionMailer::Preview.all.flat_map do |preview|
        preview.emails.filter_map do |email|
          mailer, action = mail_of(preview, email)
          page(mailer.name, action, path: "/rails/mailers/#{preview.preview_name}/#{email}") if mailer
        end
      end
    end

    def statics
      Dir.glob("**/*.html", base: Rails.public_path).map { |file| Static.new("/#{file}", { [:public, "public/#{file}"] => Page::Use.new([]) }) }
    end

    # A preview says which mail it shows in its code: BillMailer.with(bill: Bill.first).due
    def mail_of(preview, email)
      file, = preview.instance_method(email).source_location
      @sources.code(file, email).references(:message).map(&:name).each do |action, *receivers|
        mailer = Eyeball.constant(receivers.last.to_s.camelize)
        return [mailer, action] if mailer && mailer < ActionMailer::Base && mailer.action_methods.include?(action)
      end
      nil
    end

    def page(name, action, **address)
      controller = name.safe_constantize
      return unless controller.respond_to?(:_layout) # an API controller has no views

      Page.new(controller, action, views: @views[controller.view_paths.map(&:to_s) + inertia], sources: @sources, **address)
    rescue StandardError, LoadError => e
      warn "eyeball: skipped #{name}##{action}, because #{e.class}: #{e.message.lines.first&.strip}"
    end

    # Where the React, Vue or Svelte pages of Inertia are. They have the names of templates.
    def inertia
      @inertia ||= defined?(InertiaRails) ? Dir[Rails.root.join("app/{frontend,javascript}/*")].grep(%r{/pages\z}i) : []
    end
  end
end
