# frozen_string_literal: true

module Eyeball
  # Reads and parses each file once.
  class Sources
    # Most of a model, a job or a mailer has nothing to do with the page that mentions it.
    NOT_FOR_PAGES = %w[ActiveRecord::Base ActiveJob::Base Sidekiq::Job Sidekiq::Worker AbstractController::Base ActionCable::Channel::Base].freeze

    def initialize(root)
      @root = root.to_s
      @files = {}
      @classes = {}
      @codes = {}
      @rubies = {}
      @partials = {}
      @leads = {}
      @lazy = {}
      @texts = {}
    end

    # What a piece of code refers to: a template, a method, or a whole Ruby file. A React page refers to nothing in Ruby.
    def code(file, method = nil)
      @codes[[file, method]] ||= if template?(file) then Code.new(Prism.parse(compile(file)).value)
                                 elsif file.end_with?(".rb") then Code.new(*ruby(file).nodes(method))
                                 else Code.new
                                 end
    end

    # What leads from a piece of code to more of the app's own code.
    def leads(piece)
      @leads[piece] ||= code(*piece).leads.select do |lead|
        case lead.kind
        when :constant then class_files(lead.name).any?
        when :string then lead.name.include?("/")
        else true
        end
      end
    end

    # Does it matter where the texts of this piece are looked up, because of t(".title") or f.label?
    def lazy?(piece)
      return false unless code?(piece)

      @lazy.fetch(piece) { @lazy[piece] = code(*piece).references(:field).any? || code(*piece).references(:text).any? { |text| text.name.start_with?(".") } }
    end

    # Is there code to read for this piece of a page?
    def code?(piece)
      piece.first.is_a?(String) && piece.last != :rest
    end

    def ruby(file)
      @rubies[file] ||= RubyFile.new(text(file))
    end

    # The text of a file, or of a method in it.
    def text(file, method = nil)
      @texts[[file, method]] ||= method ? ruby(file).nodes(method).map(&:slice).join("\n") : File.read(file).scrub
    end

    # The code of the method or block that starts there.
    def code_at(file = nil, line = nil)
      Code.new(*(ruby(file).starting_at(line) if file))
    end

    # Is it the app's own file, and not a gem's?
    def ours?(file)
      file.start_with?("#{@root}/") && !file.start_with?("#{@root}/vendor/", "#{@root}/node_modules/")
    end

    # The file of a class or module, if that is one of the app's own.
    def file_of(constant)
      @files.fetch(constant) do
        file, = Object.const_source_location(constant.name) if constant.name && !constant.name.start_with?("#<")
        @files[constant] = (file if file && ours?(file))
      end
    end

    # The files of a class made for pages: its code and, for a component, the templates next to it. Nothing for all other
    # names.
    def class_files(name)
      @classes[name] ||= begin
        constant = Eyeball.constant(name)
        file = file_of(constant) if constant && !constant.ancestors.map(&:name).intersect?(NOT_FOR_PAGES)
        file ? [file, *Dir["#{file.delete_suffix(".rb")}{.*,/*.*}"].select { |other| template?(other) && other != file }] : []
      end
    end

    # The partials that `render @bill.comments` could mean, from ["comments", "bill"].
    def partials(names)
      @partials[names] ||= names.map { |name| "#{name.pluralize}/#{name.singularize}" }
    end

    # Is there a method with that name anywhere in the app?
    def method?(name)
      @methods ||= Dir["#{@root}/{app,lib,config,engines,packs}/**/*.rb"].flat_map { |file| text(file).scan(/\bdef (?:self\.)?([\w?!=]+)/).flatten }.to_set
      @methods.include?(name)
    end

    def template?(file)
      ActionView::Template::Handlers.extensions.include?(File.extname(file).delete(".").to_sym)
    end

    private

    def compile(file)
      source = text(file)
      handler = ActionView::Template.handler_for_extension(File.extname(file).delete("."))
      handler.call(ActionView::Template.new(source, file, handler, locals: [], format: :html), source)
    rescue StandardError, SyntaxError
      "" # a template that can't be compiled yet refers to nothing
    end
  end

  # A Ruby file as its methods, and the rest: what is left when the methods are taken out.
  class RubyFile
    # What these calls declare is used like a method: scope :late, has_many :bills.
    DECLARE = %i[scope attribute enum delegate define_method belongs_to has_one has_many has_and_belongs_to_many has_one_attached
                 has_many_attached has_rich_text attr_reader attr_accessor].freeze

    class Finder < Prism::Visitor
      attr_reader :methods, :blocks

      def initialize
        super
        @methods = []
        @blocks = []
      end

      def visit_def_node(node)
        @methods << [node.name.to_s, node]
      end

      def visit_call_node(node)
        names = DECLARE.include?(node.name) && node.receiver.nil? ? node.arguments&.arguments.to_a.grep(Prism::SymbolNode).map(&:unescaped) : []
        names.each { |name| @methods << [name, node] }
        super if names.empty?
      end

      def visit_block_node(node)
        @blocks << node
        super
      end
      alias visit_lambda_node visit_block_node
    end

    def initialize(source)
      @source = source
      @tree = Prism.parse(source).value
      @found = Finder.new.tap { |finder| finder.visit(@tree) }
      @nodes = @found.methods.group_by(&:first).transform_values { |methods| methods.map(&:last) }
      @names = @found.methods.to_h { |name, node| [node.location.start_line, name] }
    end

    # The method or block that starts on that line.
    def starting_at(line)
      (@found.methods.map(&:last) + @found.blocks).find { |node| node.location.start_line == line }
    end

    def method_at(line)
      @names[line]
    end

    def nodes(name = nil)
      name ? @nodes.fetch(name) : [@tree]
    end

    # Methods whose code is not the same in the +other+ version, and :rest if something around them isn't.
    def difference(other)
      names = (methods.keys | other.methods.keys).reject { |name| methods[name] == other.methods[name] }
      rest == other.rest ? names : [*names, :rest]
    end

    def methods
      @methods ||= @nodes.transform_values { |nodes| nodes.map { |node| tidy(node.slice) } }
    end

    def rest
      @rest ||= tidy(@nodes.values.flatten.uniq.sort_by { |node| -node.location.start_offset }.reduce(@source.b) do |source, node|
        source[0...node.location.start_offset] + source[node.location.end_offset..]
      end)
    end

    private

    # Comments and spaces don't change a page.
    def tidy(source)
      source.gsub(/^\s*#.*$/, "").gsub(/\s+/, " ").strip
    end
  end
end
