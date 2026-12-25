# frozen_string_literal: true

module Eyeball
  # One action, and everything that takes part in showing it: callbacks, templates, layout, helpers, components, texts.
  # It follows the code the way Rails would run it, but takes both sides of every "if" and remembers the condition.
  class Page
    Step = Struct.new(:piece, :view, :conditions)

    # How a page uses a piece of code: under which conditions, and where a text like t(".title") in it is looked up, if
    # it has one.
    Use = Struct.new(:conditions, :scope)

    # Rails calls these for each action, so they count if the app has its own.
    ALWAYS = %w[process_action default_url_options].freeze

    # Rails asks the "only" and "except" of a callback if they match a controller. This stands in for one.
    Asking = Struct.new(:action_name) do
      def raise_on_missing_callback_actions = false
      def available_action?(_name) = true
    end

    # +pieces+ are the pieces of code it uses, with a Use for each. A piece is:
    #
    #   [file, "bill_status"]       a method
    #   [file, nil]                 a template, or all of a class
    #   [file, :rest]               what is around the methods of a controller or helper
    #   [:missing, "bills/_old"]    a template that doesn't exist
    #   [:public, "public/404.html"]
    attr_reader :controller, :action, :routes, :path, :pieces

    # It has +routes+, or a +path+ if that is always the same. +view+ is what the action shows, if it doesn't say so itself.
    def initialize(controller, action, views:, sources:, view: action, routes: [], path: nil)
      @controller = controller
      @action = action
      @view = view
      @routes = routes
      @path = path
      @views = views
      @sources = sources
      @pieces = {}
      walk
    end

    def name
      "#{controller.controller_path}##{action}"
    end

    def get?
      path || routes.any? { |route| route.verb.to_s.match?(/\A\z|GET/) }
    end

    # "csv" if this +view+ is shown at bills.csv, not at bills. An SVG on a normal page has no page of its own, and a turbo
    # stream is loaded by one.
    def format(view)
      format = view[/\.(\w+)\z/, 1]
      return if format.nil? || format == "turbo_stream"

      format if pieces.keys.any? { |file, method| method.nil? && file.to_s.match?(%r{/[^_/][^/]*\.#{format}\.\w+\z}) }
    end

    private

    # What has the fewest conditions comes first, so each piece is found on the way that needs the least.
    def walk
      @steps = [[]]
      start
      @steps.each { |steps| steps&.each { |step| follow(step) } }
    end

    def start
      controller.ancestors.filter_map { |parent| @sources.file_of(parent) }.uniq.each { |file| use([file, :rest], nil, []) }
      [*ALWAYS, *callbacks, action].each { |name| call(controller, name, nil, []) }
      screen(@view, [])
    end

    def use(piece, view, conditions)
      scope = view ? view.gsub(%r{/_?}, ".") : "#{controller.controller_path.tr("/", ".")}.#{action}" if @sources.lazy?(piece)
      @pieces[piece] ||= Use.new(conditions, scope)
    end

    def visit(piece, view, conditions)
      (@steps[conditions.size] ||= []) << Step.new(piece, view, conditions) unless @pieces.key?(piece)
    end

    def follow(step)
      return if @pieces.key?(step.piece)

      use(step.piece, step.view, step.conditions)
      @sources.leads(step.piece).each { |lead| refer(lead.kind, lead.name, step, step.conditions | lead.conditions) }
    end

    def refer(kind, name, step, conditions)
      case kind
      when :render then step.view ? template(name, conditions, partial: true) : screen(name, conditions)
      when :partial then template(name, conditions, partial: true)
      when :string then template(name, conditions, partial: true) if @views.find(name, partial: true).any?
      when :template then screen(name, conditions)
      when :layout then step.view ? template(name, conditions, partial: true) : template("layouts/#{name}", conditions)
      when :record then record(name, conditions) || (any_screen(name, conditions) unless step.view)
      when :call then own(name, step, conditions)
      when :constant then constant(name, conditions)
      end
    end

    # What a controller shows comes with the layout.
    def screen(name, conditions)
      template(name, conditions)
      layouts.each { |layout, inside| template("layouts/#{layout}", conditions | inside) } if @views.find(name, controller._prefixes).any?
    end

    # render params[:page] can be any template of the controller. But not render BillComponent.new(bill).
    def any_screen(names, conditions)
      screen("*", [*conditions, "depends on #{names.last}"]) unless names.first == "new"
    end

    def template(name, conditions, partial: false)
      found = @views.find(name, controller._prefixes, partial: partial)
      found.each do |view, files|
        files.each { |file| visit([file, nil], view, conditions) }
      end
      Views.candidates(name, controller._prefixes, partial).each { |view| use([:missing, view], nil, conditions) } if found.empty?
    end

    # render @bill.comments: "comments" could be comments/_comment, and in an Admin controller admin/comments/_comment.
    def record(names, conditions)
      space = controller.controller_path[%r{\A.+/}]
      found = @sources.partials(names).flat_map { |name| ["#{space}#{name}", name] }.find { |name| @views.find(name, partial: true).any? }
      template(found, conditions, partial: true) if found
      found
    end

    # The layouts the page can have, each with its conditions. The controller declares a name, or a method or block that
    # returns one. Without that it's the layout with the name of the controller.
    def layouts
      @layouts ||= begin
        only, except = controller._layout_conditions.values_at(:only, :except)
        declared = controller._layout if only ? only.include?(action) : !except&.include?(action)
        case declared
        when false then []
        when String then [[declared.delete_prefix("layouts/"), []]]
        else
          place = declared.is_a?(Symbol) ? controller.instance_method(declared).source_location : declared&.source_location
          names = @sources.code_at(*place).references(:string).map { |string| [string.name, string.conditions] }
          usual = controller._prefixes.find { |prefix| layout?(prefix) }
          [*names, [usual, []]].select { |name, _| layout?(name) }
        end
      end
    end

    def layout?(name)
      @views.find("layouts/#{name}").any?
    end

    # A call without a receiver: in a view it's a helper, in a controller one of its methods.
    def own(name, step, conditions)
      file, method = step.piece
      return if method.nil? && file.end_with?(".rb") && @sources.ruby(file).methods.key?(name)

      if step.view && !controller._helper_methods.include?(name.to_sym)
        call(controller._helpers, name, step.view, conditions)
      else
        call(controller, name, nil, conditions)
      end
    end

    # Goes into a method, if it is one of the app's own.
    def call(owner, name, view, conditions)
      return unless owner.method_defined?(name) || owner.private_method_defined?(name)

      file, line = owner.instance_method(name).source_location
      return unless file && @sources.ours?(file)

      method = @sources.ruby(file).method_at(line)
      method ? visit([file, method], view, conditions) : use([file, :rest], view, conditions)
    end

    # A component, presenter, service or other class made for pages: all of its code, and the templates next to it.
    def constant(name, conditions)
      @sources.class_files(name).each { |file| visit([file, nil], name.underscore, conditions) }
    end

    # The methods that run before and after the action, and those asked in their "if:" and "unless:".
    def callbacks
      asking = Asking.new(action)
      controller._process_action_callbacks.flat_map do |callback|
        only = callback.instance_variable_get(:@if)
        except = callback.instance_variable_get(:@unless)
        filters = [only, except].map { |conditions| conditions.grep(AbstractController::Callbacks::ActionFilter) }
        next [] unless filters.first.all? { |filter| filter.match?(asking) } && filters.last.none? { |filter| filter.match?(asking) }

        [callback.filter, *only, *except].grep(Symbol)
      end
    end
  end
end
