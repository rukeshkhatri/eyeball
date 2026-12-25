# frozen_string_literal: true

require "prism"

module Eyeball
  # Reads a piece of Ruby and lists what it refers to: the partials it renders, the methods it calls, the texts it
  # translates. A template counts as Ruby too, because Rails compiles it to Ruby.
  class Code < Prism::Visitor
    # +kind+ says what +name+ is:
    #
    #   :render    render "form"             a partial in a view, a template in a controller
    #   :partial   render partial: "form"    also from any other hash: @above = { partial: "tabs" }
    #   :string    "bills/form"              any other string that could be the name of a template
    #   :template  render template: "form"      also render inertia: "bills/index", a React page
    #   :layout    render layout: "box"
    #   :record    render @bill.comments     names to guess the partial from: ["comments", "bill"]
    #   :call      bill_status(bill)         a method of the view or controller itself
    #   :message   bill.status               a method of something else: ["status", "bill"]
    #   :text      t(".title")
    #   :field     f.label :amount
    #   :constant  BillComponent
    #
    # A "*" in the name stands for a part that is only known when the page runs: "bills/#{kind}" is "bills/*".
    # +conditions+ are the ifs around it, like ["if bill.paid?"].
    Reference = Struct.new(:kind, :name, :conditions)

    # What `render`, and some other methods, take as a name.
    NAME_OPTIONS = { spacer_template: :partial, template: :template, action: :template, inertia: :template, layout: :layout }.freeze
    RENDER = %i[render render_to_string render_to_body partial! render_in].freeze
    TRANSLATE = %i[t translate].freeze
    LOCALIZE = %i[l localize].freeze
    FIELD = %i[label input].freeze

    # Calls through these go to the view's own helpers.
    VIEW = %i[helpers view_context h].freeze

    def initialize(*nodes)
      super()
      @references = []
      @conditions = []
      @spans = []
      @locals = {}
      nodes.each { |node| visit(node) }
      @references = @references.uniq.group_by(&:kind)
    end

    def references(kind)
      @references[kind] || []
    end

    # The calls of a method on something else.
    def messages(method)
      (@messages ||= references(:message).group_by { |message| message.name.first })[method] || []
    end

    # Does it call a method with that name, on anything?
    def calls?(method)
      (@called ||= Set.new(references(:call).map(&:name) + references(:message).map { |message| message.name.first })).include?(method)
    end

    # What leads to more code of the same page.
    def leads
      @references.except(:message, :text, :field).values.flatten
    end

    # The ifs around all of these lines.
    def conditions_at(lines)
      return [] if lines.empty?

      @spans.filter_map { |first, last, condition| condition if lines.min >= first && lines.max <= last }
    end

    def visit_if_node(node)
      branches(node, "if", "unless")
    end

    def visit_unless_node(node)
      branches(node, "unless", "if")
    end

    def visit_case_node(node)
      visit(node.predicate)
      node.compact_child_nodes.each do |branch|
        next if branch.equal?(node.predicate)
        next visit(branch) unless branch.is_a?(Prism::WhenNode) && node.predicate

        under("if #{text(node.predicate)} is #{branch.conditions.map { |value| text(value) }.join(" or ")}", lines(node, branch.statements)) { visit(branch) }
      end
    end

    def visit_and_node(node)
      visit(node.left)
      under("if #{text(node.left)}") { visit(node.right) }
    end

    def visit_or_node(node)
      visit(node.left)
      under("unless #{text(node.left)}") { visit(node.right) }
    end

    def visit_local_variable_write_node(node)
      @locals[node.name] = names(node.value)
      super
    end

    def visit_constant_read_node(node)
      add(:constant, node.slice)
    end

    def visit_constant_path_node(node)
      add(:constant, node.slice.delete_prefix("::"))
    end

    def visit_call_node(node)
      own?(node) ? add(:call, node.name.to_s) : add(:message, chain(node))
      arguments = node.arguments&.arguments || []
      options = arguments.last.is_a?(Prism::KeywordHashNode) || arguments.last.is_a?(Prism::HashNode) ? arguments.last.elements : []
      first = arguments.first unless options.any? && arguments.one?

      case node.name
      when *RENDER then read_render(first, options)
      when *TRANSLATE then read_text(first, option(options, :scope))
      when *LOCALIZE then add_all(:text, option(options, :format), "date.formats.", "time.formats.")
      when *FIELD then add_all(:field, first)
      when :human_attribute_name then add_all(:text, first, "activerecord.attributes.#{chain(node)[1] || "*"}.")
      end
      super
    end

    def visit_assoc_node(node)
      add_all(:partial, node.value) if key(node) == "partial"
      super
    end

    def visit_string_node(node)
      add(:string, node.unescaped) if node.content.match?(%r{\A[\w-]+(/[\w-]+)*\z})
    end

    private

    def add(kind, name, conditions = [])
      @references << Reference.new(kind, name, @conditions + conditions)
    end

    # Adds all names that an expression can stand for, with each of the +prefixes+.
    def add_all(kind, node, *prefixes)
      names(node).product(prefixes.presence || [""]) { |(name, conditions), prefix| add(kind, "#{prefix}#{name}", conditions) }
    end

    def branches(node, word, opposite)
      visit(node.predicate)
      node.compact_child_nodes.each do |branch|
        next if branch.equal?(node.predicate)

        # An "elsif" says its own condition, which is enough to read.
        next visit(branch) if branch.is_a?(Prism::IfNode)

        under("#{branch.equal?(node.statements) ? word : opposite} #{text(node.predicate)}", lines(node, branch)) { visit(branch) }
      end
    end

    # Visits what comes in the block with one more condition, that is also the one for these +lines+.
    def under(condition, lines = nil)
      @conditions += [condition]
      @spans << [*lines, condition] if lines
      yield
    ensure
      @conditions = @conditions[0...-1]
    end

    # The first and last line of a +branch+. Nil if all of the "if" is on one line, because there can be more on that line.
    def lines(node, branch)
      [branch.location.start_line, branch.location.end_line] if branch && node.location.start_line < node.location.end_line
    end

    def text(node)
      node.slice.gsub(/\s+/, " ").strip
    end

    def own?(node)
      receiver = node.receiver
      receiver.nil? || receiver.is_a?(Prism::SelfNode) || (receiver.is_a?(Prism::CallNode) && receiver.receiver.nil? && VIEW.include?(receiver.name))
    end

    def read_render(first, options)
      NAME_OPTIONS.each { |option, kind| add_all(kind, option(options, option)) }
      add_all(:render, first)
      return if names(first).any?

      chain = chain(first || option(options, :partial) || option(options, :collection))
      add(:record, chain) if chain.any?
    end

    # t(role, scope: "users.roles") can be any text under "users.roles".
    def read_text(first, scope)
      keys = scope.is_a?(Prism::ArrayNode) ? scope.elements : [scope].compact
      scope = keys.map { |key| "#{names(key).first&.first || "*"}." }.join
      found = names(first)
      found = [["*", ["depends on #{text(first)}"]]] if found.empty? && first && !scope.empty?
      found.each { |name, conditions| add(:text, "#{scope}#{name}", conditions) unless "#{scope}#{name}".start_with?("*") }
    end

    def option(options, name)
      options.find { |pair| pair.is_a?(Prism::AssocNode) && key(pair) == name.to_s }&.value
    end

    def key(pair)
      pair.key.unescaped if pair.key.is_a?(Prism::SymbolNode)
    end

    # The names an expression can stand for, each with its conditions: both sides of `paid? ? "paid" : "due"`.
    def names(node)
      case node
      when Prism::StringNode, Prism::SymbolNode
        [[node.unescaped, []]]
      when Prism::InterpolatedStringNode, Prism::InterpolatedSymbolNode
        [pattern(node)]
      when Prism::LocalVariableReadNode
        @locals[node.name] || []
      when Prism::ParenthesesNode, Prism::StatementsNode, Prism::ElseNode
        names(node.is_a?(Prism::StatementsNode) ? node.body.last : node.compact_child_nodes.first)
      when Prism::OrNode, Prism::AndNode
        names(node.left) + names(node.right)
      when Prism::IfNode
        node.compact_child_nodes.drop(1).flat_map do |branch|
          word = branch.equal?(node.statements) ? "if" : "unless"
          names(branch).map { |name, conditions| [name, ["#{word} #{text(node.predicate)}", *conditions]] }
        end
      else
        []
      end
    end

    # "bills/#{kind}" => ["bills/*", ["depends on kind"]]
    def pattern(node)
      unknown = node.parts.grep_v(Prism::StringNode).flat_map(&:compact_child_nodes).map { |part| text(part) }
      name = node.parts.map { |part| part.is_a?(Prism::StringNode) ? part.unescaped : "*" }.join
      [name, unknown.any? ? ["depends on #{unknown.join(" and ")}"] : []]
    end

    # @customer.bills.recent => ["recent", "bills", "customer"]
    def chain(node)
      case node
      when Prism::CallNode then [node.name.to_s, *chain(node.receiver)]
      when Prism::InstanceVariableReadNode, Prism::LocalVariableReadNode then [node.name.to_s.delete("@")]
      when Prism::ConstantReadNode, Prism::ConstantPathNode then [node.slice.underscore]
      else []
      end
    end
  end
end
